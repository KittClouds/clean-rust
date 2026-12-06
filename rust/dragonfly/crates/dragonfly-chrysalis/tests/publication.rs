mod common;

use std::sync::Arc;

use common::*;
use dragonfly_alex::EntityKind;
use dragonfly_chrysalis::{
    BuildFailure, BuildLimits, Generation, LexiconStore, PublishDecision, Publisher,
};

#[test]
fn out_of_order_completion_is_refused_and_the_newer_generation_is_kept() {
    let store = LexiconStore::new().unwrap();
    store
        .upsert(input(
            "e1",
            "Ann Smith",
            &[],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    let early = store.snapshot().unwrap();
    store
        .upsert(input(
            "e2",
            "Ember Gate",
            &[],
            Some(EntityKind::Location),
            None,
        ))
        .unwrap();
    let late = store.snapshot().unwrap();

    // Two builders start from nothing published. The later snapshot completes first.
    let from_early = Generation::build(&early, BuildLimits::CONSUMER).unwrap();
    let from_late = Generation::build(&late, BuildLimits::CONSUMER).unwrap();
    let publisher = Publisher::new();

    assert_eq!(
        publisher.publish(from_late, None),
        PublishDecision::Published { publication_id: 1 }
    );
    let kept = publisher.current().unwrap();
    assert_eq!(kept.lexical_revision, late.revision());

    // The earlier builder still names "nothing published", which is no longer true.
    assert_eq!(
        publisher.publish(from_early, None),
        PublishDecision::ExpectationMismatch {
            expected: None,
            current: Some(1),
        }
    );
    assert!(Arc::ptr_eq(&kept, &publisher.current().unwrap()));
}

#[test]
fn a_stale_candidate_with_a_matching_expectation_is_refused() {
    let store = LexiconStore::new().unwrap();
    store
        .upsert(input(
            "e1",
            "Ann Smith",
            &[],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    let early = store.snapshot().unwrap();
    let from_early = Generation::build(&early, BuildLimits::CONSUMER).unwrap();

    store
        .upsert(input(
            "e2",
            "Ember Gate",
            &[],
            Some(EntityKind::Location),
            None,
        ))
        .unwrap();
    let late = store.snapshot().unwrap();
    let publisher = Publisher::new();
    let from_late = Generation::build(&late, BuildLimits::CONSUMER).unwrap();
    assert!(matches!(
        publisher.publish(from_late, None),
        PublishDecision::Published { .. }
    ));

    // The expectation matches (publication 1), but the candidate is older than what is current.
    assert_eq!(
        publisher.publish(from_early, Some(1)),
        PublishDecision::Stale {
            candidate_revision: early.revision(),
            current_revision: late.revision(),
        }
    );
    assert_eq!(
        publisher.current().unwrap().lexical_revision,
        late.revision()
    );
}

#[test]
fn a_candidate_with_the_same_bundle_is_redundant_and_publishes_nothing() {
    let store = LexiconStore::new().unwrap();
    store
        .upsert(input(
            "e1",
            "Ann Smith",
            &[],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    let publisher = Publisher::new();
    let first = Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap();
    assert!(matches!(
        publisher.publish(first, None),
        PublishDecision::Published { publication_id: 1 }
    ));

    // A label-casing change advances the revision but leaves the bundle unchanged.
    store
        .upsert(input(
            "e1",
            "ann smith",
            &[],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    let again = Generation::build_reusing(
        &store.snapshot().unwrap(),
        BuildLimits::CONSUMER,
        &publisher.current().unwrap(),
    )
    .unwrap();
    assert_eq!(
        publisher.publish(again, Some(1)),
        PublishDecision::Redundant {
            current_publication_id: 1,
        }
    );
    assert_eq!(publisher.current().unwrap().publication_id, 1);
}

#[test]
fn a_candidate_whose_inventory_was_tampered_with_is_invalid_and_the_current_is_kept() {
    let store = LexiconStore::new().unwrap();
    store
        .upsert(input(
            "e1",
            "Ann Smith",
            &[],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    let publisher = Publisher::new();
    let good = Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap();
    assert!(matches!(
        publisher.publish(good, None),
        PublishDecision::Published { publication_id: 1 }
    ));
    let before = publisher.current().unwrap();

    store
        .upsert(input(
            "e2",
            "Ember Gate",
            &[],
            Some(EntityKind::Location),
            None,
        ))
        .unwrap();
    let mut tampered =
        Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap();
    let mut inventory = (*tampered.inventory).clone();
    inventory.buckets[0].entries.clear();
    tampered.inventory = Arc::new(inventory);

    match publisher.publish(tampered, Some(1)) {
        PublishDecision::Invalid(reason) => assert!(reason.contains("does not verify")),
        other => panic!("expected Invalid, got {other:?}"),
    }
    assert!(Arc::ptr_eq(&before, &publisher.current().unwrap()));
}

#[test]
fn a_candidate_whose_automaton_belongs_to_another_inventory_is_invalid() {
    let store = LexiconStore::new().unwrap();
    store
        .upsert(input(
            "e1",
            "Ann Smith",
            &[],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    let publisher = Publisher::new();
    let current = Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap();
    assert!(matches!(
        publisher.publish(current, None),
        PublishDecision::Published { publication_id: 1 }
    ));

    store
        .upsert(input(
            "e2",
            "Ember Gate",
            &[],
            Some(EntityKind::Location),
            None,
        ))
        .unwrap();
    let mut candidate =
        Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap();
    // Swap in the automaton of the first, smaller inventory. The digests still verify, because
    // they cover the inventory and not the automaton, so only the structural check can refuse it.
    let smaller = Generation::build(
        &{
            let fresh = LexiconStore::new().unwrap();
            fresh
                .upsert(input(
                    "e9",
                    "Ann Smith",
                    &[],
                    Some(EntityKind::Character),
                    None,
                ))
                .unwrap();
            fresh.snapshot().unwrap()
        },
        BuildLimits::CONSUMER,
    )
    .unwrap();
    candidate.automaton = Arc::clone(&smaller.automaton);

    match publisher.publish(candidate, Some(1)) {
        PublishDecision::Invalid(reason) => assert!(reason.contains("automaton")),
        other => panic!("expected Invalid, got {other:?}"),
    }
    assert_eq!(publisher.current().unwrap().publication_id, 1);
}

#[test]
fn a_build_over_the_resource_limit_is_refused_and_nothing_is_published() {
    let store = LexiconStore::new().unwrap();
    store
        .upsert(input(
            "e1",
            "Ann Smith",
            &[],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    store
        .upsert(input(
            "e2",
            "Ember Gate",
            &[],
            Some(EntityKind::Location),
            None,
        ))
        .unwrap();
    let snapshot = store.snapshot().unwrap();
    let tight = BuildLimits {
        max_surfaces: 3,
        ..BuildLimits::CONSUMER
    };
    match Generation::build(&snapshot, tight) {
        Err(BuildFailure::ResourceRefused { surfaces, max }) => {
            assert_eq!(max, 3);
            assert!(surfaces > 3);
        }
        Err(other) => panic!("expected ResourceRefused, got {other:?}"),
        Ok(_) => panic!("expected ResourceRefused, got a generation"),
    }
    let publisher = Publisher::new();
    assert!(publisher.current().is_none());
}

#[test]
fn a_failed_automaton_construction_leaves_the_published_generation_serving() {
    let store = LexiconStore::new().unwrap();
    store
        .upsert(input(
            "e1",
            "Ann Smith",
            &[],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    let publisher = Publisher::new();
    let good = Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap();
    assert!(matches!(
        publisher.publish(good, None),
        PublishDecision::Published { publication_id: 1 }
    ));
    let serving = publisher.current().unwrap();

    store
        .upsert(input(
            "e2",
            "Ember Gate",
            &[],
            Some(EntityKind::Location),
            None,
        ))
        .unwrap();
    // A kernel state limit of one cannot hold any automaton: construction fails.
    let starved = BuildLimits {
        max_surfaces: BuildLimits::CONSUMER.max_surfaces,
        kernel: dragonfly_aho::Limits {
            max_states: 1,
            ..dragonfly_aho::Limits::ENVELOPE
        },
    };
    match Generation::build(&store.snapshot().unwrap(), starved) {
        Err(BuildFailure::Kernel(_)) => {}
        Err(other) => panic!("expected a kernel construction failure, got {other:?}"),
        Ok(_) => panic!("a starved kernel must not build"),
    }
    assert!(Arc::ptr_eq(&serving, &publisher.current().unwrap()));
    assert_eq!(serving.publication_id, 1);
}

#[test]
fn a_serving_generation_reports_how_far_it_lags_the_live_dictionary() {
    let store = LexiconStore::new().unwrap();
    store
        .upsert(input(
            "e1",
            "Ann Smith",
            &[],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    let publisher = Publisher::new();
    assert!(publisher.status(store.revision().unwrap()).is_none());

    let generation = Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap();
    publisher.publish(generation, None);
    let status = publisher.status(store.revision().unwrap()).unwrap();
    assert!(status.is_current());
    assert_eq!(status.behind_by(), 0);

    // Two live changes the publisher has not yet seen: the serving generation is stale, and says so.
    store
        .upsert(input(
            "e2",
            "Ember Gate",
            &[],
            Some(EntityKind::Location),
            None,
        ))
        .unwrap();
    store
        .upsert(input("e3", "Iron Dawn Guard", &[], None, None))
        .unwrap();
    let stale = publisher.status(store.revision().unwrap()).unwrap();
    assert!(!stale.is_current());
    assert_eq!(stale.behind_by(), 2);
    assert_eq!(stale.lexical_revision, status.lexical_revision);
    assert_eq!(stale.publication_id, 1);
}

#[test]
fn an_expectation_against_an_empty_publisher_matches_only_none() {
    let store = LexiconStore::new().unwrap();
    store
        .upsert(input(
            "e1",
            "Ann Smith",
            &[],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    let publisher = Publisher::new();
    let candidate = Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap();
    assert_eq!(
        publisher.publish(candidate, Some(7)),
        PublishDecision::ExpectationMismatch {
            expected: Some(7),
            current: None,
        }
    );
    assert!(publisher.current().is_none());
}
