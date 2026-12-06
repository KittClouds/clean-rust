//! Failure injection for a bulk `finish`. Lives in its own test binary because the injection is
//! process-global. The `pulse` feature is enabled for tests only (dev-dependency).

mod common;

use common::*;
use dragonfly_alex::EntityKind;
use dragonfly_chrysalis::{LexiconStore, Outcome};
use incremental_fst::{pulse, FstChangeType, FstConfigOptions};

#[test]
fn a_failed_bulk_finish_keeps_the_batch_committed_and_visible_and_reconstruction_clears_it() {
    // With a threshold of one, any pending add makes a rebuild due at `finish`.
    let options = FstConfigOptions::new().with_rebuild_adds_count(1);
    let store = LexiconStore::with_map_options(Some(options)).unwrap();

    pulse::fail_next_rebuilds(1);
    let batch: Vec<_> = (0..20)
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
    let report = store.bulk_upsert(batch).unwrap();
    assert_eq!(report.outcome, Outcome::Applied);
    let reason = report
        .deferred_rebuild
        .clone()
        .expect("the failed finish is reported, not hidden");
    assert!(!reason.is_empty());

    // The batch is committed: its entries are visible and agree with the reference.
    let snapshot = store.snapshot().unwrap();
    assert_matches_reference(&snapshot);
    assert_eq!(snapshot.surface_records().unwrap().len(), 40);
    assert_eq!(store.live_keys().unwrap(), 40);

    // Reconstruction retries the fold, succeeds, and clears the deferred state.
    let change = store.reconstruct().unwrap();
    assert_eq!(change, FstChangeType::FstRebuilt);
    let cleared = store
        .upsert(input(
            "e100",
            "Other Comer",
            &[],
            Some(EntityKind::Location),
            None,
        ))
        .unwrap();
    assert!(cleared.deferred_rebuild.is_none());
    assert_matches_reference(&store.snapshot().unwrap());
}
