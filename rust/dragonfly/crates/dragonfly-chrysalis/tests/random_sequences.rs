mod common;

use std::collections::{BTreeMap, BTreeSet};

use common::*;
use dragonfly_aho::Automaton;
use dragonfly_alex::{
    canonicalize_with_offsets, compile, scan, scope_matches, EntityKind, IdMode, Inventory,
    LexiconInput, ScopeKey, SurfaceSource,
};
use dragonfly_chrysalis::{EntryKey, LexiconStore, Snapshot};

const SEEDS: [u64; 3] = [0x5EED_0001, 0xC0FF_EE77, 0x0BAD_5EED];
const STEPS: usize = 250;
const PROBES: usize = 8;

const LABELS: &[&str] = &[
    "Ann Smith",
    "Ann Marie",
    "The Smith",
    "Ember Gate",
    "Iron Dawn Guard",
    "Grand Line",
    "Ann",
    "Bob's Gate",
    "Smith",
    "the and of",
];
const ALIASES: &[&str] = &["the gate", "ember", "idg", "Ann Smith", "smith", "x y z"];
const KINDS: [Option<EntityKind>; 4] = [
    Some(EntityKind::Character),
    Some(EntityKind::Location),
    Some(EntityKind::Faction),
    None,
];
const WORLDS: [Option<&str>; 3] = [None, Some("w1"), Some("w2")];

/// Words and separators for probe texts. Some words are labels or aliases, so probes hit
/// surfaces; the rest are noise, and one non-ASCII word exercises source offsets.
const TEXT_WORDS: &[&str] = &[
    "ann",
    "Smith",
    "THE",
    "gate",
    "Ember",
    "idg",
    "x",
    "y",
    "z",
    "of",
    "Marie",
    "Dawn",
    "Guard",
    "Grand",
    "Line",
    "Bob's",
    "line",
    "Éowyn",
    "ann smith",
    "the and",
];
const SEPARATORS: &[&str] = &[" ", "  ", ", ", "-", "'", ". "];

fn random_input(rng: &mut Rng, entity: usize) -> LexiconInput {
    let label = LABELS[rng.next(LABELS.len() as u64) as usize];
    let alias_count = rng.next(3) as usize;
    let mut aliases: Vec<&str> = Vec::new();
    for _ in 0..alias_count {
        aliases.push(ALIASES[rng.next(ALIASES.len() as u64) as usize]);
    }
    let kind = KINDS[rng.next(KINDS.len() as u64) as usize];
    let world = WORLDS[rng.next(WORLDS.len() as u64) as usize];
    input(&format!("e{entity}"), label, &aliases, kind, world)
}

fn random_key(rng: &mut Rng, entity: usize) -> EntryKey {
    let world = WORLDS[rng.next(WORLDS.len() as u64) as usize];
    EntryKey {
        entity_id: format!("e{entity}"),
        scope: scope(world),
    }
}

fn random_text(rng: &mut Rng) -> String {
    let words = 1 + rng.next(8) as usize;
    let mut text = String::new();
    for index in 0..words {
        if index > 0 {
            text.push_str(SEPARATORS[rng.next(SEPARATORS.len() as u64) as usize]);
        }
        text.push_str(TEXT_WORDS[rng.next(TEXT_WORDS.len() as u64) as usize]);
    }
    text
}

/// One random store operation: a single upsert, a removal, a replacement or a bulk batch.
fn random_step(store: &LexiconStore, rng: &mut Rng) {
    match rng.next(10) {
        0..=4 => {
            let entity = rng.next(12) as usize;
            store.upsert(random_input(rng, entity)).unwrap();
        }
        5..=6 => {
            let entity = rng.next(12) as usize;
            let key = random_key(rng, entity);
            store.remove(&key).unwrap();
        }
        7 => {
            let entity = rng.next(12) as usize;
            let old = random_key(rng, entity);
            let replacement = random_input(rng, entity);
            store.replace(&old, replacement).unwrap();
        }
        _ => {
            let count = 1 + rng.next(6) as usize;
            let mut chosen = BTreeSet::new();
            while chosen.len() < count {
                chosen.insert(rng.next(12) as usize);
            }
            let batch: Vec<LexiconInput> = chosen
                .into_iter()
                .map(|entity| random_input(rng, entity))
                .collect();
            store.bulk_upsert(batch).unwrap();
        }
    }
}

/// Random sequences of single upserts, removals, replacements and bulk batches. After every step
/// the store must agree with the from-scratch derivation, surviving surfaces must keep their
/// identifiers, and new surfaces must take identifiers above every identifier observed before.
#[test]
fn random_sequences_keep_the_store_equal_to_the_reference_and_ids_stable() {
    for seed in SEEDS {
        let store = LexiconStore::new().unwrap();
        let mut rng = Rng(seed);
        let mut previous: BTreeMap<Vec<u8>, u64> = BTreeMap::new();
        let mut max_observed = 0u64;

        for _ in 0..STEPS {
            random_step(&store, &mut rng);

            let snapshot = store.snapshot().unwrap();
            assert_matches_reference(&snapshot);

            let now = ids(&snapshot);
            for (pattern, id) in &now {
                match previous.get(pattern) {
                    Some(old) => assert_eq!(old, id, "a surviving surface changed its id"),
                    None => assert!(
                        *id > max_observed,
                        "a new surface reused an identifier that was observed before"
                    ),
                }
            }
            if let Some(max_now) = now.values().max() {
                max_observed = max_observed.max(*max_now);
            }
            previous = now;
        }
    }
}

/// (source start, source end, kind, surface id, entity ids), as a recognizer reports a match.
type Known = (usize, usize, SurfaceSource, u64, Vec<String>);

/// Recognition as the compiled kernel reports it, through the Alex exact path.
fn scanned(
    automaton: &Automaton,
    stored: &Inventory,
    text: &str,
    request: &ScopeKey,
) -> Vec<Known> {
    scan(automaton, stored, text, request, IdMode::Stable)
        .expect("scan")
        .into_iter()
        .map(|m| {
            (
                m.source_span.0,
                m.source_span.1,
                m.kind,
                m.surface_id,
                m.entity_ids,
            )
        })
        .collect()
}

/// An independent recognizer with no automaton. It walks the canonical bytes left to right,
/// comparing each surface pattern directly, and takes the longest match at the first position
/// where any surface starts. A match whose entries are all out of scope still consumes its span,
/// as the exact path requires.
fn brute_force(
    reference: &Inventory,
    surface_ids: &BTreeMap<Vec<u8>, u64>,
    text: &str,
    request: &ScopeKey,
) -> Vec<Known> {
    let (canonical, offsets) = canonicalize_with_offsets(text);
    let bytes = canonical.as_bytes();
    let mut out = Vec::new();
    let mut at = 0;
    while at < bytes.len() {
        let mut best: Option<usize> = None;
        for (index, surface) in reference.surfaces.iter().enumerate() {
            let longer =
                best.is_none_or(|b| surface.pattern.len() > reference.surfaces[b].pattern.len());
            if longer && bytes[at..].starts_with(&surface.pattern) {
                best = Some(index);
            }
        }
        match best {
            None => at += 1,
            Some(index) => {
                let surface = &reference.surfaces[index];
                let len = surface.pattern.len();
                let mut entity_ids: Vec<String> = reference.buckets[surface.bucket as usize]
                    .entries
                    .iter()
                    .filter(|entry| scope_matches(&entry.scope, request))
                    .map(|entry| entry.entity_id.clone())
                    .collect();
                entity_ids.sort();
                if !entity_ids.is_empty() {
                    out.push((
                        offsets[at],
                        offsets[at + len],
                        surface.source,
                        surface_ids[&surface.pattern],
                        entity_ids,
                    ));
                }
                at += len;
            }
        }
    }
    out
}

struct Frozen {
    snapshot: Snapshot,
    automaton: Automaton,
    probes: Vec<(String, ScopeKey, Vec<Known>)>,
}

/// At sampled points in random evolution, a snapshot is compiled and probed against an
/// independent recognizer. Every later mutation then happens, and each frozen snapshot must
/// still recognize exactly what it recognized when it was taken.
#[test]
fn frozen_snapshots_recognize_what_an_independent_recognizer_says_and_keep_doing_so() {
    for seed in SEEDS {
        let store = LexiconStore::new().unwrap();
        let mut rng = Rng(seed);
        let mut frozen: Vec<Frozen> = Vec::new();
        let mut matched = 0usize;
        let mut shared = 0usize;

        for step in 0..STEPS {
            random_step(&store, &mut rng);
            if step % 10 != 9 {
                continue;
            }

            let snapshot = store.snapshot().unwrap();
            let stored = stored_inventory(&snapshot);
            let reference = reference_inventory(&snapshot);
            let surface_ids = ids(&snapshot);
            let automaton = compile(&stored).expect("automaton");

            let mut probes = Vec::new();
            for _ in 0..PROBES {
                let text = random_text(&mut rng);
                for world in WORLDS {
                    let request = scope(world);
                    let expected = brute_force(&reference, &surface_ids, &text, &request);
                    assert_eq!(
                        scanned(&automaton, &stored, &text, &request),
                        expected,
                        "text {text:?}, world {world:?}, at revision {}",
                        snapshot.revision()
                    );
                    matched += expected.len();
                    shared += expected.iter().filter(|known| known.4.len() > 1).count();
                    probes.push((text.clone(), request, expected));
                }
            }
            frozen.push(Frozen {
                snapshot,
                automaton,
                probes,
            });
        }

        // Without these, the comparison could pass vacuously or never reach the entity ordering.
        assert!(matched > 0, "probes never matched a surface");
        assert!(shared > 0, "no match carried several entity identifiers");

        for capture in &frozen {
            let stored = stored_inventory(&capture.snapshot);
            for (text, request, expected) in &capture.probes {
                assert_eq!(
                    &scanned(&capture.automaton, &stored, text, request),
                    expected,
                    "a frozen snapshot changed its recognition at revision {}",
                    capture.snapshot.revision()
                );
            }
        }
    }
}
