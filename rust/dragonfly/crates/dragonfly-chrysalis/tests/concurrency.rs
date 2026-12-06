mod common;

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};

use common::*;
use dragonfly_alex::{scan, EntityKind, IdMode, KnownMatch};
use dragonfly_chrysalis::{
    BuildLimits, EntryKey, Generation, LexiconStore, PublishDecision, Publisher,
};

const TEXT: &str = "Ann Smith and the Ember Gate, Iron Dawn Guard";
const LABELS: &[&str] = &["Ann Smith", "Ember Gate", "Iron Dawn Guard", "Smith", "Ann"];

fn fixed_scan(generation: &Generation) -> Vec<KnownMatch> {
    scan(
        &generation.automaton,
        &generation.inventory,
        TEXT,
        &scope(Some("w1")),
        IdMode::Stable,
    )
    .expect("scan")
}

/// Eight readers hold generations and scan; one writer mutates; one publisher builds from each
/// new snapshot and publishes. Invariants: a held generation never changes under its reader,
/// publication order is monotonic for every reader, every reported surface belongs to the held
/// generation, and the final published generation equals the from-scratch derivation.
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
    let first = Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap();
    assert!(matches!(
        publisher.publish(first, None),
        PublishDecision::Published { publication_id: 1 }
    ));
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
        let stop = Arc::clone(&stop);
        thread::spawn(move || {
            let mut rounds = 0u64;
            let mut published = 0u64;
            while !stop.load(Ordering::Relaxed) {
                let snapshot = store.snapshot().unwrap();
                let previous = publisher.current();
                let expected = previous
                    .as_ref()
                    .map(|generation| generation.publication_id);
                let candidate = match &previous {
                    Some(prior) => {
                        Generation::build_reusing(&snapshot, BuildLimits::CONSUMER, prior)
                    }
                    None => Generation::build(&snapshot, BuildLimits::CONSUMER),
                }
                .unwrap();
                match publisher.publish(candidate, expected) {
                    PublishDecision::Published { .. } => published += 1,
                    PublishDecision::Redundant { .. } => {}
                    other => panic!("unexpected publication decision: {other:?}"),
                }
                rounds += 1;
            }
            (rounds, published)
        })
    };

    let reader_threads: Vec<_> = (0..readers)
        .map(|_| {
            let publisher = Arc::clone(&publisher);
            let stop = Arc::clone(&stop);
            thread::spawn(move || {
                let mut last_publication = 0u64;
                let mut scans = 0u64;
                while !stop.load(Ordering::Relaxed) {
                    let held = publisher
                        .current()
                        .expect("a generation is always published");
                    assert!(
                        held.publication_id >= last_publication,
                        "publication order went backwards"
                    );
                    last_publication = held.publication_id;
                    let before = fixed_scan(&held);
                    for found in &before {
                        assert!(
                            held.inventory
                                .surfaces
                                .iter()
                                .any(|surface| surface.surface_id == found.surface_id),
                            "a match names a surface outside its generation"
                        );
                    }
                    thread::yield_now();
                    assert_eq!(
                        fixed_scan(&held),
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

    // Settle: publish the final snapshot, then compare with the from-scratch derivation.
    let final_snapshot = store.snapshot().unwrap();
    let previous = publisher.current().unwrap();
    let candidate =
        Generation::build_reusing(&final_snapshot, BuildLimits::CONSUMER, &previous).unwrap();
    let decision = publisher.publish(candidate, Some(previous.publication_id));
    assert!(
        matches!(
            decision,
            PublishDecision::Published { .. } | PublishDecision::Redundant { .. }
        ),
        "final publication: {decision:?}"
    );
    let current = publisher.current().unwrap();
    assert_eq!(current.lexical_revision, final_snapshot.revision());
    assert_eq!(
        projection(&current.inventory),
        projection(&reference_inventory(&final_snapshot))
    );
    eprintln!(
        "concurrency: {:?}, mutations {mutations}, publisher rounds {rounds} ({published} published), reader scans {scans}, final revision {}",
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
