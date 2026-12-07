mod common;

use common::*;
use dragonfly_alex::{EntityKind, LexiconInput};
use dragonfly_chrysalis::{EntryKey, LexiconStore};

fn key(entity: &str) -> EntryKey {
    EntryKey {
        entity_id: entity.to_owned(),
        scope: scope(None),
    }
}

/// Physical reconstruction reclaims removed keys from the persisted base: after half of the
/// entries are removed and the map is rebuilt, the persisted FST is smaller, the logical state
/// is the same as the reference, and the rebuild counters advanced.
#[test]
fn reconstruction_reclaims_removed_keys_from_the_persisted_base() {
    let store = LexiconStore::new().unwrap();
    let batch: Vec<LexiconInput> = (0..600)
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
    store.bulk_upsert(batch).unwrap();
    store.reconstruct().unwrap();
    let full_base = store.snapshot().unwrap().base_bytes();
    let rebuilds_full = store.metrics().unwrap().num_rebuilds;

    for i in 0..300 {
        store.remove(&key(&format!("e{i}"))).unwrap();
    }
    store.reconstruct().unwrap();
    let snapshot = store.snapshot().unwrap();
    let reduced_base = snapshot.base_bytes();

    assert!(
        reduced_base < full_base,
        "persisted base did not shrink: {full_base} -> {reduced_base}"
    );
    assert!(store.metrics().unwrap().num_rebuilds > rebuilds_full);
    assert_eq!(store.metrics().unwrap().failed_rebuilds, 0);
    assert_matches_reference(&snapshot);
    assert_eq!(store.live_keys().unwrap(), 300 * 2);
}
