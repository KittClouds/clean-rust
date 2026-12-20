mod common;

use common::*;
use dragonfly_alex::{EntityKind, LexiconInput, SurfaceSource};
use dragonfly_chrysalis::{BuildLimits, EntryKey, Generation, LexiconStore, Outcome, StoreError};
use incremental_fst::FstChangeType;

fn key(entity: &str, world: Option<&str>) -> EntryKey {
    EntryKey {
        entity_id: entity.to_owned(),
        scope: scope(world),
    }
}

#[test]
fn pending_insert_and_remove_are_visible_in_the_next_snapshot() {
    let store = LexiconStore::new().unwrap();
    let report = store
        .upsert(input(
            "e1",
            "Ann Smith",
            &[],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    assert_eq!(report.outcome, Outcome::Applied);
    assert_eq!(
        report.inserted, 2,
        "canonical 'ann smith' and auto-alias 'smith'"
    );

    let present = store.snapshot().unwrap();
    assert_matches_reference(&present);
    assert_eq!(present.surface_records().unwrap().len(), 2);

    let removed = store.remove(&key("e1", None)).unwrap();
    assert_eq!(removed.outcome, Outcome::Applied);
    assert_eq!(removed.removed, 2);
    let gone = store.snapshot().unwrap();
    assert!(gone.surface_records().unwrap().is_empty());
    assert!(gone.revision() > present.revision());

    // A snapshot keeps the state it was taken at.
    assert_eq!(present.surface_records().unwrap().len(), 2);
    assert_matches_reference(&present);
}

#[test]
fn surface_ids_are_stable_while_referenced_and_never_reused() {
    let store = LexiconStore::new().unwrap();
    store
        .upsert(input(
            "a",
            "Ann Smith",
            &[],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    let first = ids(&store.snapshot().unwrap());

    // A second entity sharing both surfaces leaves their identifiers alone.
    store
        .upsert(input(
            "b",
            "Ann Smith",
            &[],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    let second = ids(&store.snapshot().unwrap());
    assert_eq!(first, second);

    // Removing one of the two references keeps the surfaces with the survivor.
    store.remove(&key("a", None)).unwrap();
    assert_eq!(ids(&store.snapshot().unwrap()), first);

    // Removing the last reference retires them. Re-adding takes fresh identifiers.
    store.remove(&key("b", None)).unwrap();
    assert!(ids(&store.snapshot().unwrap()).is_empty());
    store
        .upsert(input(
            "c",
            "Ann Smith",
            &[],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    let third = ids(&store.snapshot().unwrap());
    assert_eq!(third.len(), 2);
    let previous_max = first.values().copied().max().unwrap();
    for id in third.values() {
        assert!(*id > previous_max, "identifier {id} reuses a retired one");
    }
}

#[test]
fn alias_change_adds_and_removes_surfaces_and_keeps_survivor_ids() {
    let store = LexiconStore::new().unwrap();
    store
        .upsert(input(
            "e1",
            "Ember Gate",
            &["the gate"],
            Some(EntityKind::Location),
            None,
        ))
        .unwrap();
    let before = ids(&store.snapshot().unwrap());
    assert!(before.contains_key(b"the gate".as_slice()));
    assert!(before.contains_key(b"ember".as_slice()));
    assert!(before.contains_key(b"ember gate".as_slice()));
    assert_matches_reference(&store.snapshot().unwrap());

    // Dropping the alias retires only its surface.
    store
        .upsert(input(
            "e1",
            "Ember Gate",
            &[],
            Some(EntityKind::Location),
            None,
        ))
        .unwrap();
    let after = ids(&store.snapshot().unwrap());
    assert!(!after.contains_key(b"the gate".as_slice()));
    assert_eq!(after[b"ember".as_slice()], before[b"ember".as_slice()]);
    assert_eq!(
        after[b"ember gate".as_slice()],
        before[b"ember gate".as_slice()]
    );
    assert_matches_reference(&store.snapshot().unwrap());
}

#[test]
fn replace_with_a_scope_change_keeps_ids_and_lets_the_automaton_be_reused() {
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
    let before = store.snapshot().unwrap();
    let first = Generation::build(&before, BuildLimits::CONSUMER).unwrap();

    let report = store
        .replace(
            &key("e1", None),
            input(
                "e1",
                "Ann Smith",
                &[],
                Some(EntityKind::Character),
                Some("w1"),
            ),
        )
        .unwrap();
    assert_eq!(report.outcome, Outcome::Applied);
    assert_eq!((report.inserted, report.removed), (0, 0), "no map change");

    let after = store.snapshot().unwrap();
    assert_matches_reference(&after);
    let second = Generation::build_reusing(&after, BuildLimits::CONSUMER, &first).unwrap();
    assert!(second.automaton_reused());
    assert_eq!(second.inventory_digest(), first.inventory_digest());
    assert_ne!(
        second.bundle_digest(),
        first.bundle_digest(),
        "scope is part of the bundle"
    );
}

#[test]
fn label_casing_change_applies_but_leaves_the_bundle_unchanged() {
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
    let first = Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap();

    let report = store
        .upsert(input(
            "e1",
            "ann smith",
            &[],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    assert_eq!(report.outcome, Outcome::Applied, "the input differs");
    assert_eq!((report.inserted, report.removed), (0, 0));

    let second =
        Generation::build_reusing(&store.snapshot().unwrap(), BuildLimits::CONSUMER, &first)
            .unwrap();
    assert!(second.automaton_reused());
    assert_eq!(second.bundle_digest(), first.bundle_digest());
}

#[test]
fn redundant_mutations_are_reported_and_do_not_advance_the_revision() {
    let store = LexiconStore::new().unwrap();
    let applied = store
        .upsert(input(
            "e1",
            "Ann Smith",
            &[],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    let revision = applied.revision;

    let again = store
        .upsert(input(
            "e1",
            "Ann Smith",
            &[],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    assert_eq!(again.outcome, Outcome::Redundant);
    assert_eq!(again.revision, revision);

    let absent = store.remove(&key("nobody", None)).unwrap();
    assert_eq!(absent.outcome, Outcome::Redundant);
    assert_eq!(absent.revision, revision);
    assert_eq!(store.revision().unwrap(), revision);
}

#[test]
fn refused_candidates_are_reported_and_not_stored() {
    let store = LexiconStore::new().unwrap();
    let report = store
        .upsert(input("e1", "the and of", &["Ember Gate", ""], None, None))
        .unwrap();
    assert_eq!(report.outcome, Outcome::Applied);
    assert_eq!(
        report.refused.len(),
        2,
        "the label and the empty alias are refused"
    );
    assert_eq!(report.inserted, 1, "only 'ember gate' is admitted");
    assert_matches_reference(&store.snapshot().unwrap());
}

#[test]
fn an_empty_entity_id_is_refused_and_nothing_changes() {
    let store = LexiconStore::new().unwrap();
    let result = store.upsert(input("", "Ann Smith", &[], None, None));
    assert_eq!(result.unwrap_err(), StoreError::EmptyEntityId);
    assert_eq!(store.revision().unwrap(), 0);
    assert_eq!(store.live_keys().unwrap(), 0);
}

#[test]
fn reconstruction_keeps_the_logical_state_and_reports_the_fold() {
    let store = LexiconStore::new().unwrap();
    let inputs: Vec<LexiconInput> = (0..600)
        .map(|i| {
            input(
                &format!("e{i}"),
                &format!("Name{i} Ridge"),
                &[],
                Some(EntityKind::Location),
                None,
            )
        })
        .collect();
    store.bulk_upsert(inputs).unwrap();
    for i in 0..300 {
        store.remove(&key(&format!("e{i}"), None)).unwrap();
    }
    let before = store.snapshot().unwrap();
    let records_before = before.surface_records().unwrap();

    let change = store.reconstruct().unwrap();
    assert_eq!(change, FstChangeType::FstRebuilt);

    let after = store.snapshot().unwrap();
    assert_eq!(after.surface_records().unwrap(), records_before);
    assert_matches_reference(&after);
    assert!(after.map_generation() > before.map_generation());
    assert_eq!(store.live_keys().unwrap(), records_before.len());
}

#[test]
fn bulk_upsert_commits_one_batch_and_matches_the_reference() {
    let store = LexiconStore::new().unwrap();
    let inputs: Vec<LexiconInput> = (0..300)
        .map(|i| {
            input(
                &format!("e{i}"),
                &format!("Name{i} Ridge"),
                &["alt"],
                Some(EntityKind::Location),
                if i % 2 == 0 { None } else { Some("w1") },
            )
        })
        .collect();
    let report = store.bulk_upsert(inputs).unwrap();
    assert_eq!(report.outcome, Outcome::Applied);
    assert!(report.deferred_rebuild.is_none());
    assert_matches_reference(&store.snapshot().unwrap());
    // Each entry has 'nameN ridge' and its auto-alias 'nameN'; 'alt' is shared by all of them.
    assert_eq!(store.live_keys().unwrap(), 601);
}

#[test]
fn a_batch_over_the_bulk_limit_is_refused_before_any_write() {
    let store = LexiconStore::new().unwrap();
    let inputs: Vec<LexiconInput> = (0..3000)
        .map(|i| {
            let first = format!("x{i}a");
            let second = format!("x{i}b");
            input(
                &format!("e{i}"),
                &format!("P{i} Q{i}"),
                &[first.as_str(), second.as_str()],
                None,
                None,
            )
        })
        .collect();
    let result = store.bulk_upsert(inputs);
    match result {
        Err(StoreError::BatchTooLarge { keys, max }) => {
            assert_eq!(max, 4096);
            assert_eq!(keys, 9000);
        }
        other => panic!("expected BatchTooLarge, got {other:?}"),
    }
    assert_eq!(store.revision().unwrap(), 0);
    assert_eq!(store.live_keys().unwrap(), 0);
}

#[test]
fn a_duplicate_identity_in_one_batch_is_refused_before_any_write() {
    let store = LexiconStore::new().unwrap();
    let result = store.bulk_upsert(vec![
        input("e1", "Ann Smith", &[], None, None),
        input("e1", "Ember Gate", &[], None, None),
    ]);
    assert!(matches!(result, Err(StoreError::DuplicateEntry(_))));
    assert_eq!(store.revision().unwrap(), 0);
}

#[test]
fn a_snapshot_compiled_during_evolution_is_the_one_it_was_taken_from() {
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
    store.remove(&key("e1", None)).unwrap();
    let late = store.snapshot().unwrap();

    let generation = Generation::build(&early, BuildLimits::CONSUMER).unwrap();
    assert_eq!(generation.lexical_revision(), early.revision());
    assert_eq!(generation.surface_count(), 2);
    assert_matches_reference(&early);
    assert_matches_reference(&late);
    assert!(early.revision() < late.revision());
}

#[test]
fn the_source_of_a_shared_surface_is_its_lowest_rank() {
    let store = LexiconStore::new().unwrap();
    // 'smith' is the auto-alias of "Ann Smith" and the canonical label of "Smith".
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
        .upsert(input("e2", "Smith", &[], None, Some("w2")))
        .unwrap();
    let snapshot = store.snapshot().unwrap();
    let records = snapshot.surface_records().unwrap();
    let smith = records
        .iter()
        .find(|record| record.pattern == b"smith")
        .expect("'smith' is stored");
    assert_eq!(smith.refs.len(), 2);
    let inventory = stored_inventory(&snapshot);
    let surface = inventory
        .surfaces
        .iter()
        .find(|surface| surface.pattern == b"smith")
        .unwrap();
    assert_eq!(surface.source, SurfaceSource::Canonical);
    assert_matches_reference(&snapshot);
}
