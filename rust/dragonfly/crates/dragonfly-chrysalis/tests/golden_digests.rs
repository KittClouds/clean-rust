//! Golden digest regression (DA-06 reproducibility, directive §65). The inventory and bundle digests of
//! a fixed lexicon are pinned to the values produced by this release. A change to the digest byte
//! stream, the profile, the kernel limits or the admission rules changes these values and fails here,
//! so such a change must be a deliberate, recorded profile or contract change, not a side effect.

mod common;

use common::*;
use dragonfly_aho::Limits;
use dragonfly_alex::EntityKind;
use dragonfly_chrysalis::generation::{bundle_digest, inventory_digest};
use dragonfly_chrysalis::{BuildLimits, Generation, LexiconStore};

fn hex(bytes: &[u8; 32]) -> String {
    bytes.iter().map(|byte| format!("{byte:02x}")).collect()
}

fn fixed_generation() -> Generation {
    let store = LexiconStore::new().unwrap();
    store
        .bulk_upsert(vec![
            input(
                "ann",
                "Ann Smith",
                &["ann"],
                Some(EntityKind::Character),
                Some("w1"),
            ),
            input(
                "ember",
                "Ember Gate",
                &[],
                Some(EntityKind::Location),
                Some("w1"),
            ),
            input(
                "guard",
                "Iron Dawn Guard",
                &[],
                Some(EntityKind::Faction),
                Some("w2"),
            ),
        ])
        .unwrap();
    Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap()
}

const GOLDEN_INVENTORY: &str = "ee6d2dd1a0439fd31da66c0e3be8879baadab54164deac938597ccf1e43213d4";
const GOLDEN_BUNDLE: &str = "09e2c7d12a8ebbe50061a6e35de80e2c0e0677a0452147aee6f2a2b383be1788";

#[test]
fn the_fixed_lexicon_has_the_released_digests() {
    let generation = fixed_generation();
    let inventory = generation.inventory();
    let inventory_hex = hex(&inventory_digest(inventory));
    let bundle_hex = hex(&bundle_digest(
        inventory,
        &inventory_digest(inventory),
        generation.profile(),
        Limits::ENVELOPE,
    ));
    assert_eq!(inventory_hex, GOLDEN_INVENTORY, "inventory digest changed");
    assert_eq!(bundle_hex, GOLDEN_BUNDLE, "bundle digest changed");
    assert_eq!(generation.inventory_digest(), inventory_digest(inventory));
    assert_eq!(
        generation.bundle_digest(),
        bundle_digest(
            inventory,
            &inventory_digest(inventory),
            generation.profile(),
            Limits::ENVELOPE
        )
    );
}
