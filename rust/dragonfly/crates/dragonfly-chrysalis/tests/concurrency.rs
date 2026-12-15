mod common;

use std::collections::BTreeMap;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

use common::*;
use dragonfly_alex::{compile_with, scan, EntityKind, IdMode, KnownMatch};
use dragonfly_chrysalis::generation::{bundle_digest, inventory_digest};
use dragonfly_chrysalis::{
    BuildLimits, EntryKey, Generation, LexiconStore, PublishDecision, Publisher,
};

const TEXT: &str = "Ann Smith and the Ember Gate, Iron Dawn Guard";
const LABELS: &[&str] = &["Ann Smith", "Ember Gate", "Iron Dawn Guard", "Smith", "Ann"];

/// What the publisher recorded for one publication. It is written under the ledger lock, in the same
/// critical section as the publication, so a reader that holds a publication finds its record.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Recorded {
    lexical_revision: u64,
    inventory_digest: [u8; 32],
    bundle_digest: [u8; 32],
}

type Ledger = Arc<Mutex<BTreeMap<u64, Recorded>>>;

fn record_of(candidate: &Generation) -> Recorded {
    Recorded {
        lexical_revision: candidate.lexical_revision(),
        inventory_digest: candidate.inventory_digest(),
        bundle_digest: candidate.bundle_digest(),
    }
}

fn fixed_scan(generation: &Generation) -> Vec<KnownMatch> {
    scan(
        generation.automaton(),
        generation.inventory(),
        TEXT,
        &scope(Some("w1")),
        IdMode::Stable,
    )
    .expect("scan")
}

/// The generation-specific cross-check. The held generation must be the one the ledger recorded under
/// its publication identifier (reader-to-metadata association). Its digests must recompute from the
/// inventory it holds. Its automaton must answer exactly as an automaton compiled independently from
/// that same inventory. Returns the served matches.
fn cross_check(held: &Generation, ledger: &Ledger) -> Vec<KnownMatch> {
    let recorded = ledger
        .lock()
        .unwrap()
        .get(&held.publication_id())
        .copied()
        .unwrap_or_else(|| panic!("publication {} is not in the ledger", held.publication_id()));
    assert_eq!(
        recorded.lexical_revision,
        held.lexical_revision(),
        "revision association"
    );
    assert_eq!(
        recorded.inventory_digest,
        held.inventory_digest(),
        "inventory digest association"
    );
    assert_eq!(
        recorded.bundle_digest,
        held.bundle_digest(),
        "bundle digest association"
    );

    let inventory = held.inventory();
    let recomputed_inventory = inventory_digest(inventory);
    assert_eq!(
        recomputed_inventory,
        held.inventory_digest(),
        "the held inventory does not recompute its digest"
    );
    assert_eq!(
        bundle_digest(
            inventory,
            &recomputed_inventory,
            held.profile(),
            held.kernel_limits()
        ),
        held.bundle_digest(),
        "the held bundle does not recompute its digest"
    );

    let served = fixed_scan(held);
    let independent = compile_with(inventory, held.kernel_limits()).expect("independent compile");
    let expected = scan(
        &independent,
        inventory,
        TEXT,
        &scope(Some("w1")),
        IdMode::Stable,
    )
    .expect("scan");
    assert_eq!(
        served, expected,
        "the held automaton does not answer for its own inventory"
    );
    served
}

/// Eight readers hold generations and scan; one writer mutates; one publisher builds from each new
/// snapshot and publishes. Invariants: a held generation never changes under its reader; publication
/// order is monotonic for every reader; every reported surface belongs to the held generation; every
/// held generation passes the generation-specific cross-check; and the final published generation equals
/// the from-scratch derivation.
fn run(duration: Duration, readers: usize) {
    let store = Arc::new(LexiconStore::new().unwrap());
    store
        .upsert(input(
            "seed",
            "Ann Smith",
            &[],
            Some(EntityKind::Character),
            Some("w1"),
        ))
        .unwrap();
    let publisher = Arc::new(Publisher::new());
    let ledger: Ledger = Arc::new(Mutex::new(BTreeMap::new()));
    let first = Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap();
    {
        let mut recorded = ledger.lock().unwrap();
        let record = record_of(&first);
        assert!(matches!(
            publisher.publish(first, None),
            PublishDecision::Published { publication_id: 1 }
        ));
        recorded.insert(1, record);
    }
    let stop = Arc::new(AtomicBool::new(false));

    let writer = {
        let store = Arc::clone(&store);
        let stop = Arc::clone(&stop);
        thread::spawn(move || {
            let mut rng = Rng(0xA11C_E000);
            let mut mutations = 0u64;
            while !stop.load(Ordering::Relaxed) {
                let entity = rng.next(40);
                if rng.next(3) == 0 {
                    store
                        .remove(&EntryKey {
                            entity_id: format!("e{entity}"),
                            scope: scope(Some("w1")),
                        })
                        .unwrap();
                } else {
                    let label = LABELS[rng.next(LABELS.len() as u64) as usize];
                    store
                        .upsert(input(
                            &format!("e{entity}"),
                            label,
                            &[],
                            Some(EntityKind::Character),
                            Some("w1"),
                        ))
                        .unwrap();
                }
                mutations += 1;
            }
            mutations
        })
    };

    let publisher_thread = {
        let store = Arc::clone(&store);
        let publisher = Arc::clone(&publisher);
        let ledger = Arc::clone(&ledger);
        let stop = Arc::clone(&stop);
        thread::spawn(move || {
            let mut rounds = 0u64;
            let mut published = 0u64;
            while !stop.load(Ordering::Relaxed) {
                let snapshot = store.snapshot().unwrap();
                let previous = publisher.current();
                let expected = previous
                    .as_ref()
                    .map(|generation| generation.publication_id());
                let candidate = match &previous {
                    Some(prior) => {
                        Generation::build_reusing(&snapshot, BuildLimits::CONSUMER, prior)
                    }
                    None => Generation::build(&snapshot, BuildLimits::CONSUMER),
                }
                .unwrap();
                let record = record_of(&candidate);
                // The ledger lock spans the publication, so no reader can hold a publication before
                // its record is in the ledger.
                let mut recorded = ledger.lock().unwrap();
                match publisher.publish(candidate, expected) {
                    PublishDecision::Published { publication_id } => {
                        recorded.insert(publication_id, record);
                        published += 1;
                    }
                    PublishDecision::Redundant { .. } => {}
                    other => panic!("unexpected publication decision: {other:?}"),
                }
                drop(recorded);
                rounds += 1;
            }
            (rounds, published)
        })
    };

    let reader_threads: Vec<_> = (0..readers)
        .map(|_| {
            let publisher = Arc::clone(&publisher);
            let ledger = Arc::clone(&ledger);
            let stop = Arc::clone(&stop);
            thread::spawn(move || {
                let mut last_publication = 0u64;
                let mut scans = 0u64;
                while !stop.load(Ordering::Relaxed) {
                    let held = publisher
                        .current()
                        .expect("a generation is always published");
                    assert!(
                        held.publication_id() >= last_publication,
                        "publication order went backwards"
                    );
                    last_publication = held.publication_id();
                    let before = cross_check(&held, &ledger);
                    for found in &before {
                        assert!(
                            held.inventory()
                                .surfaces
                                .iter()
                                .any(|surface| surface.surface_id == found.surface_id),
                            "a match names a surface outside its generation"
                        );
                    }
                    thread::yield_now();
                    assert_eq!(
                        cross_check(&held, &ledger),
                        before,
                        "a held generation changed under its reader"
                    );
                    scans += 1;
                }
                scans
            })
        })
        .collect();

    let deadline = Instant::now() + duration;
    while Instant::now() < deadline {
        thread::sleep(Duration::from_millis(50));
    }
    stop.store(true, Ordering::Relaxed);
    let mutations = writer.join().unwrap();
    let (rounds, published) = publisher_thread.join().unwrap();
    let scans: u64 = reader_threads.into_iter().map(|t| t.join().unwrap()).sum();
    let replacements = ledger.lock().unwrap().len() - 1;
    assert!(
        replacements > 0 || duration < Duration::from_secs(1),
        "no generation was replaced during the run"
    );

    // Settle: publish the final snapshot, then compare with the from-scratch derivation.
    let final_snapshot = store.snapshot().unwrap();
    let previous = publisher.current().unwrap();
    let candidate =
        Generation::build_reusing(&final_snapshot, BuildLimits::CONSUMER, &previous).unwrap();
    let record = record_of(&candidate);
    let decision = {
        let mut recorded = ledger.lock().unwrap();
        let decision = publisher.publish(candidate, Some(previous.publication_id()));
        if let PublishDecision::Published { publication_id } = decision {
            recorded.insert(publication_id, record);
        }
        decision
    };
    assert!(
        matches!(
            decision,
            PublishDecision::Published { .. } | PublishDecision::Redundant { .. }
        ),
        "final publication: {decision:?}"
    );
    let current = publisher.current().unwrap();
    assert_eq!(current.lexical_revision(), final_snapshot.revision());
    cross_check(&current, &ledger);
    assert_eq!(
        projection(current.inventory()),
        projection(&reference_inventory(&final_snapshot))
    );
    eprintln!(
        "concurrency: {:?}, mutations {mutations}, publisher rounds {rounds} ({published} published, {replacements} replacements), reader scans {scans} (each cross-checked twice), final revision {}",
        duration,
        final_snapshot.revision()
    );
}

#[test]
fn readers_writer_and_publisher_run_concurrently_without_violating_invariants() {
    run(Duration::from_secs(3), 8);
}

#[test]
#[ignore = "60-second run required by the DA-04 acceptance profile; run with --ignored"]
fn sixty_second_run_with_eight_readers_one_writer_and_one_publisher() {
    run(Duration::from_secs(60), 8);
}
