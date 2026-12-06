//! Chrysalis-integrated consumer (directive §66). It keeps the lexicon in a `LexiconStore`, publishes
//! a recognition generation, scans text through the serving generation, renews recognition after a
//! change, reuses the automaton after a metadata-only change, and shows typed refusals. Run it with
//! `cargo run --release --example integrated_consumer`.
//!
//! The demonstration returns a transcript. `tests/consumer_transcript.rs` compares it byte for byte
//! with `tests/transcripts/integrated_consumer.transcript`.

use std::fmt::Write as _;

use dragonfly_aho::Limits;
use dragonfly_alex::{scan, EntityKind, IdMode, LexiconInput, ScopeKey};
use dragonfly_chrysalis::{
    BuildLimits, Generation, LexiconStore, PublishDecision, Publisher, StoreLimits,
};

const TEXT: &str = "Ann Smith and the Ember Gate, Iron Dawn Guard. Ann left the Ember Gate.";

fn world(id: &str) -> ScopeKey {
    ScopeKey {
        world_id: Some(id.to_owned()),
        ..ScopeKey::default()
    }
}

fn entry(entity: &str, label: &str, aliases: &[&str], kind: EntityKind) -> LexiconInput {
    LexiconInput {
        entity_id: entity.to_owned(),
        label: label.to_owned(),
        aliases: aliases.iter().map(|alias| (*alias).to_owned()).collect(),
        kind: Some(kind),
        scope: world("w1"),
    }
}

/// Runs the whole demonstration and returns the transcript.
pub fn run() -> String {
    let mut out = String::new();

    // 1. The lexicon lives in the store. A bulk load is one coherent revision.
    let store = LexiconStore::new().expect("store");
    store
        .bulk_upsert(vec![
            entry("ann", "Ann Smith", &["ann"], EntityKind::Character),
            entry("ember", "Ember Gate", &[], EntityKind::Location),
            entry("guard", "Iron Dawn Guard", &[], EntityKind::Faction),
        ])
        .expect("bulk load");
    writeln!(
        out,
        "store: revision={} live_keys={}",
        store.revision().unwrap(),
        store.live_keys().unwrap()
    )
    .unwrap();

    // 2. Publish the first recognition generation.
    let publisher = Publisher::new();
    let first = Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER)
        .expect("first generation");
    writeln!(
        out,
        "publish 1: {}",
        describe(&publisher.publish(first, None))
    )
    .unwrap();
    let serving = publisher.current().expect("serving generation");
    write_scan(&mut out, "scan of publication 1", &serving);

    // 3. A metadata-only change (casing). The fingerprint is unchanged, so the automaton is reused and
    //    the publication is redundant.
    store
        .upsert(entry("ember", "EMBER GATE", &[], EntityKind::Location))
        .expect("casing change");
    let snapshot = store.snapshot().unwrap();
    writeln!(
        out,
        "after casing change: currency={:?} lexical_behind_by={}",
        publisher.status(&snapshot).expect("status").currency(),
        publisher
            .status(&snapshot)
            .expect("status")
            .lexical_behind_by()
    )
    .unwrap();
    let renewal = Generation::build_reusing(&snapshot, BuildLimits::CONSUMER, &serving)
        .expect("metadata renewal");
    writeln!(
        out,
        "metadata renewal: automaton reused={}",
        renewal.automaton_reused()
    )
    .unwrap();
    writeln!(
        out,
        "publish metadata renewal: {}",
        describe(&publisher.publish(renewal, Some(serving.publication_id())))
    )
    .unwrap();

    // 4. A recognition change. The serving generation is stale until the renewal is published.
    store
        .upsert(entry("ember", "Ember Gate Keep", &[], EntityKind::Location))
        .expect("recognition change");
    let snapshot = store.snapshot().unwrap();
    writeln!(
        out,
        "after recognition change: currency={:?}",
        publisher.status(&snapshot).expect("status").currency()
    )
    .unwrap();
    let renewal = Generation::build_reusing(&snapshot, BuildLimits::CONSUMER, &serving)
        .expect("recognition renewal");
    writeln!(
        out,
        "recognition renewal: automaton reused={}",
        renewal.automaton_reused()
    )
    .unwrap();
    writeln!(
        out,
        "publish recognition renewal: {}",
        describe(&publisher.publish(renewal, Some(serving.publication_id())))
    )
    .unwrap();
    let current = publisher.current().expect("serving generation");
    writeln!(
        out,
        "after publication: currency={:?}",
        publisher
            .status(&store.snapshot().unwrap())
            .expect("status")
            .currency()
    )
    .unwrap();
    write_scan(&mut out, "scan of the renewed publication", &current);

    // 5. Resource refusal in the store. The refused write changes nothing.
    let limited = LexiconStore::with_limits(
        None,
        StoreLimits {
            max_live_keys: 3,
            max_bulk_keys: 4096,
        },
    )
    .expect("limited store");
    limited
        .bulk_upsert(vec![
            entry("a", "Ann", &[], EntityKind::Character),
            entry("b", "Ember", &[], EntityKind::Location),
            entry("c", "Iron", &[], EntityKind::Faction),
        ])
        .expect("three keys fit the limit");
    let refused = limited
        .upsert(entry("d", "Gate", &[], EntityKind::Location))
        .expect_err("the fourth key is refused");
    writeln!(
        out,
        "live-key limit: {refused:?}; live_keys={} revision={}",
        limited.live_keys().unwrap(),
        limited.revision().unwrap()
    )
    .unwrap();

    // 6. Resource refusal in the build. The failed build leaves the serving generation in place.
    let tight = BuildLimits {
        max_surfaces: BuildLimits::CONSUMER.max_surfaces,
        kernel: Limits {
            max_patterns: 2,
            ..Limits::ENVELOPE
        },
    };
    match Generation::build(&store.snapshot().unwrap(), tight) {
        Ok(_) => writeln!(out, "tight build: unexpectedly accepted").unwrap(),
        Err(failure) => writeln!(out, "tight build: refused with {failure:?}").unwrap(),
    }
    writeln!(
        out,
        "serving publication after the refused build: {}",
        publisher
            .current()
            .expect("serving generation")
            .publication_id()
    )
    .unwrap();

    out
}

fn describe(decision: &PublishDecision) -> String {
    match decision {
        PublishDecision::Published { publication_id } => format!("published {publication_id}"),
        PublishDecision::Redundant {
            current_publication_id,
        } => format!("redundant (current {current_publication_id})"),
        PublishDecision::Stale {
            candidate_revision,
            current_revision,
        } => format!("stale (candidate {candidate_revision}, current {current_revision})"),
        PublishDecision::ExpectationMismatch { expected, current } => {
            format!("expectation mismatch (expected {expected:?}, current {current:?})")
        }
        PublishDecision::Invalid(reason) => format!("invalid: {reason}"),
    }
}

fn write_scan(out: &mut String, title: &str, generation: &Generation) {
    let matches = scan(
        generation.automaton(),
        generation.inventory(),
        TEXT,
        &world("w1"),
        IdMode::Stable,
    )
    .expect("scan");
    writeln!(
        out,
        "{title}: publication {} with {} match(es)",
        generation.publication_id(),
        matches.len()
    )
    .unwrap();
    for found in &matches {
        let (start, end) = found.source_span;
        writeln!(
            out,
            "  {:?} [{start}, {end}) {:?} entities={:?}",
            &TEXT[start..end],
            found.kind,
            found.entity_ids
        )
        .unwrap();
    }
}

#[allow(dead_code)]
fn main() {
    print!("{}", run());
}
