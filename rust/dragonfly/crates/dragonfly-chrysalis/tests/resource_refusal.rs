//! Resource refusal (directive section 60; envelope T-REF). Every refusal is typed, happens before any
//! write, and leaves the committed logical state, the revision, the recognition fingerprint and the
//! serving generation exactly as they were. The store keeps accepting valid work afterwards.

mod common;

use common::*;
use dragonfly_aho::{BuildError, Limits};
use dragonfly_alex::{EntityKind, Refusal};
use dragonfly_chrysalis::{
    BuildFailure, BuildLimits, Generation, LexiconStore, PublishDecision, Publisher, StoreError,
    StoreLimits,
};

fn small_store(max_live_keys: usize, max_bulk_keys: usize) -> LexiconStore {
    LexiconStore::with_limits(
        None,
        StoreLimits {
            max_live_keys,
            max_bulk_keys,
        },
    )
    .unwrap()
}

/// Publishes the store's current state and returns the publisher and the serving publication id.
fn serve(store: &LexiconStore) -> (Publisher, u64) {
    let publisher = Publisher::new();
    let generation = Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap();
    assert!(matches!(
        publisher.publish(generation, None),
        PublishDecision::Published { publication_id: 1 }
    ));
    (publisher, 1)
}

#[test]
fn the_live_key_limit_refuses_growth_and_preserves_the_committed_state() {
    let store = small_store(3, 4096);
    for (id, label) in [("e1", "Ann"), ("e2", "Ember"), ("e3", "Iron")] {
        store.upsert(input(id, label, &[], None, None)).unwrap();
    }
    assert_eq!(store.live_keys().unwrap(), 3);
    let (publisher, serving) = serve(&store);
    let revision = store.revision().unwrap();
    let before = store.snapshot().unwrap();
    let fingerprint = before.recognition_fingerprint();

    // A fourth surface would be the fourth live key.
    assert_eq!(
        store
            .upsert(input("e4", "Gate", &[], None, None))
            .unwrap_err(),
        StoreError::KeyLimit { keys: 4, max: 3 }
    );
    assert_eq!(
        store.revision().unwrap(),
        revision,
        "the revision does not advance"
    );
    assert_eq!(store.live_keys().unwrap(), 3, "the map is unchanged");
    let after = store.snapshot().unwrap();
    assert_eq!(after.recognition_fingerprint(), fingerprint);
    assert_eq!(after.entries().len(), 3);
    after.check_coherence().unwrap();

    // The serving generation is the one that was published, and an unchanged rebuild is redundant.
    let rebuilt = Generation::build(&after, BuildLimits::CONSUMER).unwrap();
    assert_eq!(
        publisher.publish(rebuilt, Some(serving)),
        PublishDecision::Redundant {
            current_publication_id: 1
        }
    );

    // A replacement that keeps the count at the limit is admitted: "Ann" becomes "Anna".
    store.upsert(input("e1", "Anna", &[], None, None)).unwrap();
    assert_eq!(store.live_keys().unwrap(), 3);
    store.snapshot().unwrap().check_coherence().unwrap();
}

#[test]
fn the_bulk_batch_limit_refuses_before_any_write() {
    let store = small_store(3, 2);
    let batch = vec![
        input("e1", "Ann", &[], None, None),
        input("e2", "Ember", &[], None, None),
        input("e3", "Iron", &[], None, None),
    ];
    assert_eq!(
        store.bulk_upsert(batch).unwrap_err(),
        StoreError::BatchTooLarge { keys: 3, max: 2 }
    );
    assert_eq!(store.revision().unwrap(), 0);
    assert_eq!(store.live_keys().unwrap(), 0);
    assert!(store.snapshot().unwrap().entries().is_empty());
}

#[test]
fn a_bulk_batch_that_would_exceed_the_live_limit_commits_nothing() {
    let store = small_store(3, 4);
    store
        .bulk_upsert(vec![
            input("e1", "Ann", &[], None, None),
            input("e2", "Ember", &[], None, None),
        ])
        .unwrap();
    assert_eq!(store.revision().unwrap(), 1);
    let fingerprint = store.snapshot().unwrap().recognition_fingerprint();

    // Within the batch limit (3 <= 4) but over the live limit (2 + 3 = 5 > 3).
    assert_eq!(
        store
            .bulk_upsert(vec![
                input("e3", "Iron", &[], None, None),
                input("e4", "Gate", &[], None, None),
                input("e5", "Stone", &[], None, None),
            ])
            .unwrap_err(),
        StoreError::KeyLimit { keys: 5, max: 3 }
    );
    assert_eq!(store.revision().unwrap(), 1);
    assert_eq!(store.live_keys().unwrap(), 2);
    let after = store.snapshot().unwrap();
    assert_eq!(after.recognition_fingerprint(), fingerprint);
    after.check_coherence().unwrap();
}

#[test]
fn a_kernel_refusal_fails_the_build_and_leaves_the_serving_generation() {
    let store = small_store(16, 4096);
    store
        .bulk_upsert(vec![
            input("e1", "Ann", &[], None, None),
            input("e2", "Ember", &[], None, None),
        ])
        .unwrap();
    let (publisher, serving) = serve(&store);
    let snapshot = store.snapshot().unwrap();

    // Each refusal is a typed kernel error. Surfaces are "ann" (3 bytes) and "ember" (5 bytes).
    let refusals = [
        (
            Limits {
                max_patterns: 1,
                ..Limits::ENVELOPE
            },
            "TooManyPatterns",
        ),
        (
            Limits {
                max_pattern_bytes: 4,
                ..Limits::ENVELOPE
            },
            "PatternTooLong",
        ),
        (
            Limits {
                max_total_pattern_bytes: 6,
                ..Limits::ENVELOPE
            },
            "TotalPatternBytesExceeded",
        ),
        (
            Limits {
                max_states: 3,
                ..Limits::ENVELOPE
            },
            "StateLimitExceeded",
        ),
    ];
    for (kernel, name) in refusals {
        let limits = BuildLimits {
            max_surfaces: BuildLimits::CONSUMER.max_surfaces,
            kernel,
        };
        let failure = match Generation::build(&snapshot, limits) {
            Ok(_) => panic!("{name} must refuse the build"),
            Err(failure) => failure,
        };
        let BuildFailure::Kernel(error) = failure else {
            panic!("{name}: expected a kernel refusal, got {failure:?}");
        };
        let matched = matches!(
            (name, &error),
            (
                "TooManyPatterns",
                BuildError::TooManyPatterns { count: 2, max: 1 }
            ) | (
                "PatternTooLong",
                BuildError::PatternTooLong { len: 5, max: 4, .. }
            ) | (
                "TotalPatternBytesExceeded",
                BuildError::TotalPatternBytesExceeded { max: 6, .. }
            ) | (
                "StateLimitExceeded",
                BuildError::StateLimitExceeded { max: 3 }
            )
        );
        assert!(matched, "{name}: unexpected refusal {error:?}");

        // The failed build did not touch the publisher or the store.
        assert_eq!(publisher.current().unwrap().publication_id(), serving);
        assert_eq!(store.revision().unwrap(), 1);
    }
    // The consumer limits still build, so the failures were the limits and not the store.
    assert!(Generation::build(&snapshot, BuildLimits::CONSUMER).is_ok());
}

#[test]
fn a_surface_longer_than_the_consumer_key_length_is_refused_at_admission_and_not_stored() {
    let store = small_store(16, 4096);
    let longest_admitted = "a".repeat(256);
    let too_long = "a".repeat(257);
    let report = store
        .upsert(input("e1", &too_long, &[], None, None))
        .unwrap();
    assert_eq!(report.refused.len(), 1);
    assert!(matches!(
        report.refused[0].refusal,
        Refusal::TooLong { bytes: 257 }
    ));
    assert_eq!(
        store.live_keys().unwrap(),
        0,
        "a refused surface is not stored"
    );

    // The boundary is inclusive: 256 bytes is admitted.
    let report = store
        .upsert(input("e2", &longest_admitted, &[], None, None))
        .unwrap();
    assert!(report.refused.is_empty());
    assert_eq!(store.live_keys().unwrap(), 1);
    store.snapshot().unwrap().check_coherence().unwrap();
}

#[test]
fn a_refused_change_does_not_poison_the_store() {
    let store = small_store(1, 4096);
    store.upsert(input("e1", "Ann", &[], None, None)).unwrap();
    assert!(matches!(
        store.upsert(input("e2", "Ember", &[], None, None)),
        Err(StoreError::KeyLimit { keys: 2, max: 1 })
    ));
    // Removing the entry frees the key, and the store accepts new work normally.
    store
        .remove(&dragonfly_chrysalis::EntryKey {
            entity_id: "e1".to_owned(),
            scope: dragonfly_alex::ScopeKey::default(),
        })
        .unwrap();
    store
        .upsert(input("e2", "Ember", &[], Some(EntityKind::Location), None))
        .unwrap();
    assert_eq!(store.live_keys().unwrap(), 1);
    store.snapshot().unwrap().check_coherence().unwrap();
}

#[test]
fn a_build_over_the_surface_limit_is_refused_before_compilation() {
    let store = small_store(16, 4096);
    store
        .bulk_upsert(vec![
            input("e1", "Ann", &[], None, None),
            input("e2", "Ember", &[], None, None),
        ])
        .unwrap();
    let (publisher, serving) = serve(&store);
    let snapshot = store.snapshot().unwrap();

    // Two surfaces against a limit of one: the refusal comes from the build, before any compilation.
    let limits = BuildLimits {
        max_surfaces: 1,
        kernel: Limits::ENVELOPE,
    };
    let failure = match Generation::build(&snapshot, limits) {
        Ok(_) => panic!("a build over the surface limit must be refused"),
        Err(failure) => failure,
    };
    assert_eq!(
        failure,
        BuildFailure::ResourceRefused {
            surfaces: 2,
            max: 1
        }
    );
    assert_eq!(publisher.current().unwrap().publication_id(), serving);
    assert_eq!(store.revision().unwrap(), 1);
}
