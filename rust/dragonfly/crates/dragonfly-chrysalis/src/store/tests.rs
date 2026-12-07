//! Unit tests that need the store's private state: incoherence, poisoning and failed capture.

use std::sync::Arc;

use dragonfly_alex::{EntityKind, LexiconInput, ScopeKey};

use super::*;
use crate::generation::{BuildFailure, BuildLimits, Generation};

fn one_entry(entity: &str, label: &str) -> LexiconInput {
    LexiconInput {
        entity_id: entity.to_owned(),
        label: label.to_owned(),
        aliases: Vec::new(),
        kind: Some(EntityKind::Character),
        scope: ScopeKey::default(),
    }
}

fn store_with_one_entry() -> (LexiconStore, Snapshot) {
    let store = LexiconStore::new().unwrap();
    store.upsert(one_entry("e1", "Ann Smith")).unwrap();
    let snapshot = store.snapshot().unwrap();
    (store, snapshot)
}

#[test]
fn a_snapshot_whose_catalog_lost_a_surface_is_incoherent_and_builds_nothing() {
    let (_store, snapshot) = store_with_one_entry();
    let mut catalog = (*snapshot.catalog).clone();
    let first = catalog.surfaces.keys().next().unwrap().clone();
    catalog.surfaces.remove(&first);
    let tampered = Snapshot {
        revision: snapshot.revision,
        checkpoint: snapshot.checkpoint.clone(),
        catalog: Arc::new(catalog),
    };

    match tampered.surface_records() {
        Err(StoreError::Incoherent(message)) => assert!(message.contains("keys")),
        other => panic!("expected Incoherent, got {other:?}"),
    }
    match Generation::build(&tampered, BuildLimits::CONSUMER) {
        Err(BuildFailure::Store(StoreError::Incoherent(_))) => {}
        Err(other) => panic!("expected a store incoherence failure, got {other:?}"),
        Ok(_) => panic!("an incoherent snapshot must not build a generation"),
    }
}

#[test]
fn a_surface_id_that_disagrees_between_map_and_catalog_is_incoherent() {
    let (_store, snapshot) = store_with_one_entry();
    let mut catalog = (*snapshot.catalog).clone();
    let key = catalog.surfaces.keys().next().unwrap().clone();
    catalog.surfaces.get_mut(&key).unwrap().id += 1000;
    let tampered = Snapshot {
        revision: snapshot.revision,
        checkpoint: snapshot.checkpoint.clone(),
        catalog: Arc::new(catalog),
    };
    match tampered.surface_records() {
        Err(StoreError::Incoherent(message)) => assert!(message.contains("surface id")),
        other => panic!("expected Incoherent, got {other:?}"),
    }
}

#[test]
fn a_surface_with_no_references_is_incoherent() {
    let (_store, snapshot) = store_with_one_entry();
    let mut catalog = (*snapshot.catalog).clone();
    let key = catalog.surfaces.keys().next().unwrap().clone();
    catalog.surfaces.get_mut(&key).unwrap().refs.clear();
    let tampered = Snapshot {
        revision: snapshot.revision,
        checkpoint: snapshot.checkpoint.clone(),
        catalog: Arc::new(catalog),
    };
    match tampered.surface_records() {
        Err(StoreError::Incoherent(message)) => assert!(message.contains("no references")),
        other => panic!("expected Incoherent, got {other:?}"),
    }
}

#[test]
fn a_poisoned_store_refuses_snapshot_capture_and_mutation_without_changing_state() {
    let (store, before) = store_with_one_entry();
    store.writer.lock().unwrap().poisoned = true;

    assert_eq!(store.snapshot().err(), Some(StoreError::Poisoned));
    assert_eq!(store.revision().err(), Some(StoreError::Poisoned));
    assert_eq!(
        store.upsert(one_entry("e2", "Ember Gate")).err(),
        Some(StoreError::Poisoned)
    );
    // The snapshot taken before poisoning is still coherent and still describes that state.
    assert_eq!(before.surface_records().unwrap().len(), 2);
}
