//! DA-05: which changes renew recognition, and which do not. Each case states the rule it checks.
//! Reuse must be shown by compilation avoided and by the same recognition output as a full build.

mod common;

use std::sync::Arc;

use common::*;
use dragonfly_aho::Limits;
use dragonfly_alex::EntityKind;
use dragonfly_chrysalis::{
    BuildLimits, EntryKey, Generation, LexiconStore, PublishDecision, Publisher,
};

fn key(entity: &str, world: Option<&str>) -> EntryKey {
    EntryKey {
        entity_id: entity.to_owned(),
        scope: scope(world),
    }
}

fn seeded_store() -> LexiconStore {
    let store = LexiconStore::new().unwrap();
    store
        .upsert(input(
            "e1",
            "Ann Smith",
            &["ann"],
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
    store
}

/// Publishes the store's current state and returns the publisher and the serving generation.
fn published(store: &LexiconStore) -> (Publisher, Arc<Generation>) {
    let publisher = Publisher::new();
    let generation = Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap();
    assert!(matches!(
        publisher.publish(generation, None),
        PublishDecision::Published { publication_id: 1 }
    ));
    let current = publisher.current().unwrap();
    (publisher, current)
}

/// The candidate for the store's current state, with the serving generation as predecessor.
fn candidate(store: &LexiconStore, current: &Generation) -> Generation {
    Generation::build_reusing(&store.snapshot().unwrap(), BuildLimits::CONSUMER, current).unwrap()
}

// Rule: a change that leaves the effective recognition contract as it was changes nothing.

#[test]
fn redundant_insertion_and_absent_removal_compile_nothing() {
    let store = seeded_store();
    let (_, current) = published(&store);

    store
        .upsert(input(
            "e1",
            "Ann Smith",
            &["ann"],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    store.remove(&key("absent", None)).unwrap();

    let next = candidate(&store, &current);
    assert!(next.automaton_reused);
    assert!(Arc::ptr_eq(&next.automaton, &current.automaton));
    assert!(Arc::ptr_eq(&next.inventory, &current.inventory));
    assert_eq!(
        next.recognition_fingerprint,
        current.recognition_fingerprint
    );
}

// Rule: a reference change that keeps the surface's lowest-rank source and its bucket membership
// renews nothing, even though the surface's references changed.

#[test]
fn dropping_an_alias_that_repeats_the_label_renews_nothing() {
    let store = LexiconStore::new().unwrap();
    store
        .upsert(input(
            "e1",
            "Ann Smith",
            &["ann smith"],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    let (_, current) = published(&store);
    // Premise: one surface carries the entry twice, once as the label and once as the alias.
    let carried_twice = store
        .snapshot()
        .unwrap()
        .surface_records()
        .unwrap()
        .iter()
        .any(|record| record.refs.len() == 2);
    assert!(carried_twice, "the premise of this test does not hold");

    store
        .upsert(input(
            "e1",
            "Ann Smith",
            &[],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();

    let next = candidate(&store, &current);
    assert!(next.automaton_reused);
    assert_eq!(next.inventory_digest, current.inventory_digest);
    assert_eq!(next.bundle_digest, current.bundle_digest);
    assert_eq!(
        next.recognition_fingerprint,
        current.recognition_fingerprint
    );
}

#[test]
fn physical_reconstruction_and_arena_reclamation_do_not_renew_recognition() {
    let store = seeded_store();
    store
        .upsert(input("e3", "Iron Dawn Guard", &[], None, None))
        .unwrap();
    store.remove(&key("e3", None)).unwrap();
    let (_, current) = published(&store);

    // Physical identity changes: the map is rebuilt and its arena reclaimed. Recognition does not.
    let rebuilds = store.metrics().unwrap().num_rebuilds;
    store.reconstruct().unwrap();
    assert!(store.metrics().unwrap().num_rebuilds > rebuilds);

    let next = candidate(&store, &current);
    assert!(next.automaton_reused);
    assert!(Arc::ptr_eq(&next.automaton, &current.automaton));
    assert_eq!(next.bundle_digest, current.bundle_digest);
}

#[test]
fn a_metadata_only_change_reuses_the_generation_without_compilation() {
    let store = seeded_store();
    let (_, current) = published(&store);

    // Casing changes the label only. The normalized surfaces, phrase keys, sources and entries
    // are unchanged, so the recognition contract is unchanged.
    store
        .upsert(input(
            "e1",
            "ANN SMITH",
            &["ann"],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();

    let next = candidate(&store, &current);
    assert!(next.automaton_reused);
    assert!(Arc::ptr_eq(&next.inventory, &current.inventory));
    assert_eq!(next.bundle_digest, current.bundle_digest);
    assert_eq!(
        next.recognition_fingerprint,
        current.recognition_fingerprint
    );
}

// Rule: a change to an admitted pattern, its identifier, or the recognition envelope renews it.

#[test]
fn a_new_admitted_pattern_requires_renewal() {
    let store = seeded_store();
    let (_, current) = published(&store);
    store
        .upsert(input("e3", "Iron Dawn Guard", &[], None, None))
        .unwrap();

    let next = candidate(&store, &current);
    assert!(!next.automaton_reused);
    assert_ne!(next.inventory_digest, current.inventory_digest);
    assert_ne!(
        next.recognition_fingerprint,
        current.recognition_fingerprint
    );
}

#[test]
fn a_removed_admitted_pattern_requires_renewal() {
    let store = seeded_store();
    let (_, current) = published(&store);
    store.remove(&key("e2", None)).unwrap();

    let next = candidate(&store, &current);
    assert!(!next.automaton_reused);
    assert_ne!(next.inventory_digest, current.inventory_digest);
}

#[test]
fn a_changed_surface_identifier_requires_renewal() {
    let store = seeded_store();
    let (_, current) = published(&store);
    // The surface is dropped and admitted again. Its identifier is new, so the automaton, which
    // reports identifiers, must be rebuilt even though the lexical content is the same.
    store.remove(&key("e2", None)).unwrap();
    store
        .upsert(input(
            "e2",
            "Ember Gate",
            &[],
            Some(EntityKind::Location),
            None,
        ))
        .unwrap();

    let next = candidate(&store, &current);
    assert!(!next.automaton_reused);
    assert_ne!(next.inventory_digest, current.inventory_digest);
}

#[test]
fn removing_and_readmitting_within_one_change_set_keeps_the_identifier() {
    // Contrast with `a_changed_surface_identifier_requires_renewal`: in one change set the surface
    // is not collected, so it keeps its identifier and the inventory returns to the published one.
    let store = seeded_store();
    let (publisher, current) = published(&store);
    let before = store.snapshot().unwrap().surface_records().unwrap();

    store
        .replace(
            &key("e2", None),
            input("e2", "Ember Gate", &[], Some(EntityKind::Location), None),
        )
        .unwrap();

    assert_eq!(store.snapshot().unwrap().surface_records().unwrap(), before);
    let next = candidate(&store, &current);
    assert!(next.automaton_reused);
    assert_eq!(
        publisher.publish(next, Some(1)),
        PublishDecision::Redundant {
            current_publication_id: 1
        }
    );
}

#[test]
fn a_different_kernel_envelope_or_normalization_profile_refuses_reuse() {
    let store = seeded_store();
    let (_, current) = published(&store);
    let snapshot = store.snapshot().unwrap();

    let other_envelope = BuildLimits {
        max_surfaces: BuildLimits::CONSUMER.max_surfaces,
        kernel: Limits {
            max_states: 1 << 20,
            ..Limits::ENVELOPE
        },
    };
    let by_envelope = Generation::build_reusing(&snapshot, other_envelope, &current).unwrap();
    assert!(!by_envelope.automaton_reused);

    let mut foreign = Generation::build(&snapshot, BuildLimits::CONSUMER).unwrap();
    foreign.profile = "alex-surface-v0";
    let by_profile = Generation::build_reusing(&snapshot, BuildLimits::CONSUMER, &foreign).unwrap();
    assert!(!by_profile.automaton_reused);
    assert_eq!(by_profile.inventory_digest, current.inventory_digest);
}

// Rule: eligibility that affects recognition renews the bundle. The automaton is reused only when
// it does not encode the change.

#[test]
fn an_eligibility_change_renews_the_bundle_and_reuses_the_automaton() {
    let store = seeded_store();
    let (publisher, current) = published(&store);
    store
        .replace(
            &key("e2", None),
            input(
                "e2",
                "Ember Gate",
                &[],
                Some(EntityKind::Location),
                Some("w1"),
            ),
        )
        .unwrap();

    let next = candidate(&store, &current);
    assert!(
        next.automaton_reused,
        "the scope is not encoded in the automaton"
    );
    assert_eq!(next.inventory_digest, current.inventory_digest);
    assert_ne!(
        next.bundle_digest, current.bundle_digest,
        "the scope is part of the bundle"
    );
    assert_ne!(
        next.recognition_fingerprint,
        current.recognition_fingerprint
    );
    assert_eq!(
        publisher.publish(next, Some(1)),
        PublishDecision::Published { publication_id: 2 }
    );
}

// Rule: a candidate that shares the serving objects is verified once, when it was published. A
// candidate that only claims to share them, with altered digests, is still refused.

#[test]
fn a_shared_candidate_with_an_altered_digest_is_still_refused() {
    let store = seeded_store();
    let (publisher, current) = published(&store);
    store
        .upsert(input(
            "e1",
            "Ann Smith",
            &["ann"],
            Some(EntityKind::Character),
            Some("w1"),
        ))
        .unwrap();

    let mut tampered = candidate(&store, &current);
    assert!(Arc::ptr_eq(&tampered.automaton, &current.automaton));
    tampered.bundle_digest[0] ^= 1;
    match publisher.publish(tampered, Some(1)) {
        PublishDecision::Invalid(reason) => assert!(reason.contains("bundle digest")),
        other => panic!("an altered digest must be refused, got {other:?}"),
    }
    assert_eq!(
        publisher.current().unwrap().publication_id,
        1,
        "the serving generation is kept"
    );
}

// Rule: cancelled and returned-to states publish nothing new.

#[test]
fn a_batch_that_cancels_before_publication_publishes_nothing_and_reuses_the_automaton() {
    let store = seeded_store();
    let (publisher, current) = published(&store);

    store
        .upsert(input("e3", "Iron Dawn Guard", &[], None, None))
        .unwrap();
    store.remove(&key("e3", None)).unwrap();

    // Two lexical revisions passed, and the serving generation is two behind.
    assert_eq!(store.revision().unwrap(), current.lexical_revision + 2);
    let next = candidate(&store, &current);
    assert!(next.automaton_reused);
    assert_eq!(next.bundle_digest, current.bundle_digest);
    assert_eq!(
        publisher.publish(next, Some(1)),
        PublishDecision::Redundant {
            current_publication_id: 1
        }
    );
}

#[test]
fn returning_to_the_published_effective_inventory_is_recognised() {
    let store = seeded_store();
    let (publisher, current) = published(&store);

    store
        .upsert(input(
            "e1",
            "Ann Smith",
            &["ann", "smithy"],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    store
        .upsert(input(
            "e1",
            "Ann Smith",
            &["ann"],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();

    let next = candidate(&store, &current);
    assert!(next.automaton_reused);
    assert_eq!(
        publisher.publish(next, Some(1)),
        PublishDecision::Redundant {
            current_publication_id: 1
        }
    );
}

// Rule: the fingerprint is exact. Equal fingerprints mean equal digests, and the reuse path gives
// the same digests as a full derivation.

#[derive(Clone, Copy, PartialEq, Eq)]
enum Step {
    Upsert,
    Remove,
    Relabel,
    Reconstruct,
}

fn random_mutation(store: &LexiconStore, rng: &mut Rng) {
    const LABELS: &[&str] = &[
        "Ann Smith",
        "Ember Gate",
        "Iron Dawn",
        "Grand Line",
        "Ann",
        "Smith",
    ];
    const ALIASES: &[&str] = &["ember", "idg", "ann smith", "x y"];
    let step = match rng.next(6) {
        0..=2 => Step::Upsert,
        3 => Step::Remove,
        4 => Step::Relabel,
        _ => Step::Reconstruct,
    };
    let entity = format!("e{}", rng.next(8));
    let label = LABELS[rng.next(LABELS.len() as u64) as usize];
    let alias = ALIASES[rng.next(ALIASES.len() as u64) as usize];
    let aliases: Vec<&str> = if rng.next(2) == 0 {
        vec![alias]
    } else {
        Vec::new()
    };
    let world = [None, Some("w1")][rng.next(2) as usize];
    match step {
        Step::Upsert => {
            store
                .upsert(input(&entity, label, &aliases, None, world))
                .unwrap();
        }
        Step::Remove => {
            store.remove(&key(&entity, world)).unwrap();
        }
        Step::Relabel => {
            store
                .upsert(input(&entity, &label.to_uppercase(), &aliases, None, world))
                .unwrap();
        }
        Step::Reconstruct => {
            store.reconstruct().unwrap();
        }
    }
}

#[test]
fn the_fingerprint_agrees_exactly_with_the_digests_on_random_sequences() {
    // Non-vacuity: both unchanged and changed consecutive states must occur, and both must be
    // reached through the fast path and through a full derivation.
    let (mut unchanged, mut changed, mut reuse_hits) = (0usize, 0usize, 0usize);
    for seed in [0x1357_9BDFu64, 0x2468_ACE0, 0xFEED_FACE] {
        let store = LexiconStore::new().unwrap();
        let mut rng = Rng(seed);
        let mut previous: Option<Arc<Generation>> = None;
        for _ in 0..200 {
            random_mutation(&store, &mut rng);
            let snapshot = store.snapshot().unwrap();
            snapshot.check_coherence().unwrap();
            let full = Arc::new(Generation::build(&snapshot, BuildLimits::CONSUMER).unwrap());

            if let Some(prior) = &previous {
                let reused =
                    Generation::build_reusing(&snapshot, BuildLimits::CONSUMER, prior).unwrap();
                assert_eq!(reused.inventory_digest, full.inventory_digest);
                assert_eq!(reused.bundle_digest, full.bundle_digest);
                assert_eq!(reused.surface_count, full.surface_count);

                let same_fingerprint =
                    prior.recognition_fingerprint == full.recognition_fingerprint;
                let same_digests = prior.inventory_digest == full.inventory_digest
                    && prior.bundle_digest == full.bundle_digest;
                assert_eq!(
                    same_fingerprint,
                    same_digests,
                    "fingerprint and digests disagree at revision {}",
                    snapshot.revision()
                );
                if same_fingerprint {
                    unchanged += 1;
                    assert!(
                        reused.automaton_reused,
                        "an unchanged fingerprint must reuse the automaton"
                    );
                    assert!(Arc::ptr_eq(&reused.inventory, &prior.inventory));
                } else {
                    changed += 1;
                }
                if reused.automaton_reused {
                    reuse_hits += 1;
                }
            }
            previous = Some(full);
        }
    }
    assert!(
        unchanged > 0,
        "no unchanged consecutive state was exercised"
    );
    assert!(changed > 0, "no changed consecutive state was exercised");
    assert!(reuse_hits > 0, "the reuse path was never exercised");
}
