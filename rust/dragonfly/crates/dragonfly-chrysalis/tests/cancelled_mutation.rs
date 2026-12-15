//! A mutation whose map operation fails part-way is rolled back completely. Its own process,
//! because the failure injection is process-global.

mod common;

use common::*;
use dragonfly_alex::EntityKind;
use dragonfly_chrysalis::{LexiconStore, StoreError};
use incremental_fst::{pulse, FstConfigOptions};

#[test]
fn a_mutation_that_fails_midway_is_rolled_back_and_leaves_no_partial_state() {
    // With a threshold of two, the first add of a mutation is buffered and the second triggers a
    // rebuild. The injected rebuild failure therefore lands on the second map insert, after the
    // first one has already been applied.
    let options = FstConfigOptions::new().with_rebuild_adds_count(2);
    let store = LexiconStore::with_map_options(Some(options)).unwrap();

    pulse::fail_next_rebuilds(1);
    let result = store.upsert(input(
        "e1",
        "Ann Smith",
        &[],
        Some(EntityKind::Character),
        None,
    ));
    assert!(
        matches!(result, Err(StoreError::Map(_))),
        "the injected failure must surface, got {result:?}"
    );

    // The first applied insert was undone: nothing is live, the revision did not advance, and the
    // snapshot is coherent and empty.
    assert_eq!(store.live_keys().unwrap(), 0);
    assert_eq!(store.revision().unwrap(), 0);
    let snapshot = store.snapshot().unwrap();
    assert!(snapshot.surface_records().unwrap().is_empty());
    assert!(snapshot.entries().is_empty());

    // The store is usable afterwards, and the retried mutation reaches the reference state.
    store
        .upsert(input(
            "e1",
            "Ann Smith",
            &[],
            Some(EntityKind::Character),
            None,
        ))
        .unwrap();
    assert_eq!(store.live_keys().unwrap(), 2);
    assert_matches_reference(&store.snapshot().unwrap());
}
