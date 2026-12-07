//! DA-06 publication lifecycle at the consumer envelope (T-LIFE): capture, compile and publish of 200,000 surfaces.
//!
//! Each stage is timed separately, and the whole path is timed as one interval:
//! capture (`LexiconStore::snapshot`), compile (`Generation::build`, or `Generation::build_reusing` on a
//! renewal) and publish (`Publisher::publish`).
//!
//! - Initial publication: five repetitions, each into a fresh publisher.
//! - Renewal: five repetitions. Each adds one new entity with a new label, which changes the recognition
//!   inventory, and then runs the same three stages against the generation already being served.
//!
//! The bound is 2.0 s (the Chrysalis D-4 bound, the same as the envelope's T-LIFE). The pass criterion
//! uses the median of the five total intervals.
//!
//! Run from this directory with `cargo run --release --bin da06_lifecycle`. Writes
//! `../benchmarks/DA06-LIFECYCLE-200000-V01.json`.

use std::path::PathBuf;
use std::time::Instant;

use dragonfly_alex::{LexiconInput, ScopeKey};
use dragonfly_chrysalis::{BuildLimits, Generation, LexiconStore, PublishDecision, Publisher};
use serde_json::{json, Value};

const COUNT: usize = 200_000;
const REPS: usize = 5;
const T_LIFE_SECONDS: f64 = 2.0;

/// Alex-shaped synthetic label: three tokens, unique by its numeric token, lowercase ASCII. Same
/// generator as the DA-04, DA-05 and DA-06 accounting harnesses.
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

fn entry(index: usize) -> LexiconInput {
    LexiconInput {
        entity_id: format!("entity-{index}"),
        label: label(index),
        aliases: Vec::new(),
        kind: None,
        scope: ScopeKey::default(),
    }
}

fn load(store: &LexiconStore, count: usize) {
    let mut next = 0;
    while next < count {
        let end = (next + 4096).min(count);
        let batch = (next..end).map(entry).collect();
        store.bulk_upsert(batch).expect("bulk load");
        next = end;
    }
}

#[derive(Clone, Copy)]
struct Stages {
    capture: f64,
    compile: f64,
    publish: f64,
}

impl Stages {
    fn total(&self) -> f64 {
        self.capture + self.compile + self.publish
    }
}

fn median(mut values: Vec<f64>) -> f64 {
    values.sort_by(|a, b| a.partial_cmp(b).expect("finite timing"));
    values[values.len() / 2]
}

fn summary(runs: &[Stages]) -> Value {
    let totals: Vec<f64> = runs.iter().map(Stages::total).collect();
    let max = totals.iter().copied().fold(0.0_f64, f64::max);
    json!({
        "repetitions": runs.len(),
        "capture_median_seconds": median(runs.iter().map(|s| s.capture).collect()),
        "compile_median_seconds": median(runs.iter().map(|s| s.compile).collect()),
        "publish_median_seconds": median(runs.iter().map(|s| s.publish).collect()),
        "total_median_seconds": median(totals.clone()),
        "total_max_seconds": max,
        "total_runs_seconds": totals,
    })
}

fn main() {
    let build_profile = if cfg!(debug_assertions) {
        "debug (INVALID for timing)"
    } else {
        "release"
    };

    let store = LexiconStore::new().expect("store");
    let load_started = Instant::now();
    load(&store, COUNT);
    let bulk_load_seconds = load_started.elapsed().as_secs_f64();
    let live_keys = store.live_keys().expect("live keys");
    assert_eq!(live_keys, COUNT, "bulk load must hold every surface");

    // Initial publication: fresh publisher each repetition.
    let mut initial = Vec::with_capacity(REPS);
    for _ in 0..REPS {
        let publisher = Publisher::new();
        let t0 = Instant::now();
        let snapshot = store.snapshot().expect("capture");
        let t1 = Instant::now();
        let candidate = Generation::build(&snapshot, BuildLimits::CONSUMER).expect("compile");
        let t2 = Instant::now();
        let decision = publisher.publish(candidate, None);
        let t3 = Instant::now();
        assert!(
            matches!(decision, PublishDecision::Published { publication_id: 1 }),
            "initial publication: {decision:?}"
        );
        initial.push(Stages {
            capture: (t1 - t0).as_secs_f64(),
            compile: (t2 - t1).as_secs_f64(),
            publish: (t3 - t2).as_secs_f64(),
        });
    }

    // Renewal: each repetition replaces the label of one existing entity, which changes the recognition
    // inventory while the store stays at the consumer key limit. The automaton is recompiled because the
    // inventory changed.
    let publisher = Publisher::new();
    let first = Generation::build(&store.snapshot().expect("capture"), BuildLimits::CONSUMER)
        .expect("compile");
    assert!(matches!(
        publisher.publish(first, None),
        PublishDecision::Published { publication_id: 1 }
    ));
    let mut expected = 1u64;
    let mut renewal = Vec::with_capacity(REPS);
    for rep in 0..REPS {
        store
            .upsert(LexiconInput {
                label: label(COUNT + rep),
                ..entry(rep)
            })
            .expect("renewal mutation");
        let t0 = Instant::now();
        let snapshot = store.snapshot().expect("capture");
        let t1 = Instant::now();
        let serving = publisher.current().expect("a generation is served");
        let candidate = Generation::build_reusing(&snapshot, BuildLimits::CONSUMER, &serving)
            .expect("compile");
        assert!(
            !candidate.automaton_reused(),
            "a recognition change must recompile the automaton"
        );
        let t2 = Instant::now();
        let decision = publisher.publish(candidate, Some(expected));
        let t3 = Instant::now();
        match decision {
            PublishDecision::Published { publication_id } => expected = publication_id,
            other => panic!("renewal {rep} did not publish: {other:?}"),
        }
        renewal.push(Stages {
            capture: (t1 - t0).as_secs_f64(),
            compile: (t2 - t1).as_secs_f64(),
            publish: (t3 - t2).as_secs_f64(),
        });
    }
    assert_eq!(
        publisher.current().expect("served").surface_count(),
        COUNT,
        "the final generation must hold every surface"
    );
    assert_eq!(store.live_keys().expect("live keys"), COUNT);

    // Resource refusal at the consumer key limit: one more entity is refused with a typed error, and
    // nothing changes.
    let refusal = store
        .upsert(entry(COUNT + REPS))
        .expect_err("the key limit must refuse a surface beyond the consumer envelope");
    let refusal_text = format!("{refusal:?}");
    assert!(
        matches!(
            refusal,
            dragonfly_chrysalis::StoreError::KeyLimit { keys, max } if keys == COUNT + 1 && max == COUNT
        ),
        "unexpected refusal: {refusal_text}"
    );
    assert_eq!(store.live_keys().expect("live keys"), COUNT);

    let initial_summary = summary(&initial);
    let renewal_summary = summary(&renewal);
    let initial_ok = initial_summary["total_median_seconds"].as_f64().unwrap() <= T_LIFE_SECONDS;
    let renewal_ok = renewal_summary["total_median_seconds"].as_f64().unwrap() <= T_LIFE_SECONDS;

    let out = json!({
        "schema": "dragonfly-da06-lifecycle-benchmark/v01",
        "directive": "DRAGONFLY-I-DA-01-V01",
        "phase": "DA-06",
        "subject": "dragonfly-chrysalis LexiconStore -> Generation -> Publisher, consumer limits",
        "surfaces": COUNT,
        "inventory": "labelled synthetic, Alex-shaped three-token labels (same generator as the DA-04 to DA-06 harnesses)",
        "limits": {
            "store": "StoreLimits::CONSUMER (max_live_keys 200000, max_bulk_keys 4096)",
            "build": "BuildLimits::CONSUMER (max_surfaces 200000, kernel Limits::ENVELOPE)",
        },
        "host": "AMD Ryzen 7 5800X3D, 8 cores / 16 logical, 31.9 GiB, Windows 11 Pro, x86_64-pc-windows-msvc",
        "toolchain": "rustc 1.96.0",
        "build_profile": build_profile,
        "bulk_load_seconds_untimed_for_t_life": bulk_load_seconds,
        "live_keys": live_keys,
        "renewal_mutations": "label replacement of existing entities (live keys unchanged)",
        "key_limit_refusal_after_renewals": refusal_text,
        "initial_publication": initial_summary,
        "renewal_publication": renewal_summary,
        "t_life": {
            "threshold_seconds": T_LIFE_SECONDS,
            "initial_median_pass": initial_ok,
            "renewal_median_pass": renewal_ok,
            "pass": initial_ok && renewal_ok,
        },
    });
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("benchmarks")
        .join("DA06-LIFECYCLE-200000-V01.json");
    std::fs::write(&path, serde_json::to_string_pretty(&out).expect("json") + "\n")
        .expect("write benchmark receipt");
    println!(
        "initial total median {:.4}s, renewal total median {:.4}s, pass={}",
        initial_summary["total_median_seconds"].as_f64().unwrap(),
        renewal_summary["total_median_seconds"].as_f64().unwrap(),
        initial_ok && renewal_ok
    );
    println!("wrote {}", path.display());
}
