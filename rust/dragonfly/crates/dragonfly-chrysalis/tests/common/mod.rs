#![allow(dead_code)]

use std::collections::BTreeMap;

use dragonfly_alex::{EntityKind, Inventory, LexiconInput, ScopeKey, SurfaceSource};
use dragonfly_chrysalis::Snapshot;

pub fn scope(world: Option<&str>) -> ScopeKey {
    ScopeKey {
        world_id: world.map(str::to_owned),
        ..ScopeKey::default()
    }
}

pub fn input(
    entity: &str,
    label: &str,
    aliases: &[&str],
    kind: Option<EntityKind>,
    world: Option<&str>,
) -> LexiconInput {
    LexiconInput {
        entity_id: entity.to_owned(),
        label: label.to_owned(),
        aliases: aliases.iter().map(|alias| (*alias).to_owned()).collect(),
        kind,
        scope: scope(world),
    }
}

/// What a scan reads, without surface ids or bucket numbering. Two inventories with equal
/// projections are interchangeable for recognition.
pub type Projection = Vec<(Vec<u8>, SurfaceSource, String, Vec<(String, ScopeKey)>)>;

pub fn projection(inventory: &Inventory) -> Projection {
    inventory
        .surfaces
        .iter()
        .map(|surface| {
            let bucket = &inventory.buckets[surface.bucket as usize];
            (
                surface.pattern.clone(),
                surface.source,
                bucket.phrase_key.clone(),
                bucket
                    .entries
                    .iter()
                    .map(|entry| (entry.entity_id.clone(), entry.scope.clone()))
                    .collect(),
            )
        })
        .collect()
}

/// The inventory the store reports, derived from its coherent records.
pub fn stored_inventory(snapshot: &Snapshot) -> Inventory {
    Inventory::build(&snapshot.surface_records().expect("coherent snapshot"))
        .expect("inventory from stored records")
}

/// The inventory derived from scratch from the snapshot's entries, with the Alex grouping rules.
pub fn reference_inventory(snapshot: &Snapshot) -> Inventory {
    Inventory::from_inputs(&snapshot.entries())
        .expect("reference inventory")
        .0
}

pub fn assert_matches_reference(snapshot: &Snapshot) {
    assert_eq!(
        projection(&stored_inventory(snapshot)),
        projection(&reference_inventory(snapshot)),
        "store disagrees with the from-scratch derivation at revision {}",
        snapshot.revision()
    );
}

/// Surface identifiers of a snapshot, keyed by pattern.
pub fn ids(snapshot: &Snapshot) -> BTreeMap<Vec<u8>, u64> {
    snapshot
        .surface_records()
        .expect("coherent snapshot")
        .into_iter()
        .map(|record| (record.pattern, record.surface_id))
        .collect()
}

/// Deterministic xorshift generator. No external randomness.
pub struct Rng(pub u64);

impl Rng {
    pub fn next(&mut self, bound: u64) -> u64 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        self.0 % bound
    }
}
