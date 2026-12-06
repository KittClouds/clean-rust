//! FFQ-03 concurrency tests.
//!
//! Each container guards its state with one `RwLock`. Writers take the write lock. Readers,
//! checkpoints and searches take the read lock. A stream copies what it needs under the read
//! lock and then holds nothing. The tests below check the consequences:
//!
//! - several writers at once lose no updates, so the "one active writer" envelope is a
//!   throughput recommendation, not a safety requirement;
//! - snapshots and checkpoints taken while a writer runs are always a prefix of its inserts;
//! - a live stream never blocks a writer, even on the same thread;
//! - a panic inside a mutation is not atomic (characterised, not assumed away).

use incremental_fst::{FstChangeType, FstConfigOptions, IncrementalFstMap, IncrementalFstSet};
use std::collections::{BTreeMap, BTreeSet};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{mpsc, Arc};
use std::thread;
use std::time::{Duration, Instant};

const WATCHDOG: Duration = Duration::from_secs(60);

/// Runs `body` on its own thread. A deadlock fails the test instead of hanging it.
fn within_watchdog<T: Send + 'static>(body: impl FnOnce() -> T + Send + 'static) -> T {
    let (tx, rx) = mpsc::channel();
    thread::spawn(move || {
        let _ = tx.send(body());
    });
    match rx.recv_timeout(WATCHDOG) {
        Ok(value) => value,
        Err(mpsc::RecvTimeoutError::Timeout) => panic!("operation did not finish: deadlock"),
        Err(mpsc::RecvTimeoutError::Disconnected) => panic!("operation panicked"),
    }
}

fn key(i: u32) -> Vec<u8> {
    format!("p{i:05}").into_bytes()
}

/// Asserts that `keys` is exactly the first `keys.len()` keys of the writer's sequence.
fn assert_prefix_of_inserts(keys: &[Vec<u8>]) {
    for (idx, got) in keys.iter().enumerate() {
        assert_eq!(
            got,
            &key(idx as u32),
            "snapshot is not a prefix of the inserts"
        );
    }
}

#[test]
fn a_live_stream_does_not_block_writers_on_the_same_thread() {
    within_watchdog(|| {
        let set = IncrementalFstSet::new(Some(FstConfigOptions::new().with_rebuild_adds_count(4)))
            .unwrap();
        for i in 0..10u8 {
            set.insert([b'a' + i]).unwrap();
        }
        let stream = set.stream().unwrap();
        set.insert(b"zz").unwrap();
        set.remove(b"a").unwrap();
        set.force_rebuild().unwrap();
        // The stream still shows the state at the moment it was created.
        assert_eq!(stream.count(), 10);
    });
}

#[test]
fn snapshots_taken_during_one_writer_are_always_a_prefix_of_its_inserts() {
    const KEYS: u32 = 1_500;
    let set = Arc::new(
        IncrementalFstSet::new(Some(FstConfigOptions::new().with_rebuild_adds_count(64))).unwrap(),
    );
    let done = Arc::new(AtomicBool::new(false));

    let readers: Vec<_> = (0..4)
        .map(|_| {
            let set = Arc::clone(&set);
            let done = Arc::clone(&done);
            thread::spawn(move || {
                let (mut last, mut snapshots) = (0usize, 0usize);
                loop {
                    let finished = done.load(Ordering::Acquire);
                    let keys: Vec<Vec<u8>> = set.stream().unwrap().collect();
                    assert!(keys.len() >= last, "snapshot went backwards");
                    assert_prefix_of_inserts(&keys);
                    last = keys.len();
                    snapshots += 1;
                    if finished {
                        break;
                    }
                }
                snapshots
            })
        })
        .collect();

    let writer = {
        let set = Arc::clone(&set);
        let done = Arc::clone(&done);
        thread::spawn(move || {
            for i in 0..KEYS {
                set.insert(key(i)).unwrap();
            }
            done.store(true, Ordering::Release);
        })
    };
    writer.join().unwrap();
    let snapshots: usize = readers.into_iter().map(|h| h.join().unwrap()).sum();
    eprintln!("FFQ-03 prefix snapshots: {snapshots} taken by 4 readers during {KEYS} inserts");
    assert_eq!(set.len().unwrap(), KEYS as usize);
}

#[test]
fn checkpoints_taken_during_writes_restore_to_a_prefix_state() {
    const KEYS: u32 = 1_000;
    let set = Arc::new(
        IncrementalFstSet::new(Some(FstConfigOptions::new().with_rebuild_adds_count(32))).unwrap(),
    );
    let done = Arc::new(AtomicBool::new(false));
    let writer = {
        let set = Arc::clone(&set);
        let done = Arc::clone(&done);
        thread::spawn(move || {
            for i in 0..KEYS {
                set.insert(key(i)).unwrap();
            }
            done.store(true, Ordering::Release);
        })
    };

    let (mut restored_count, mut last_revision, mut last_generation) = (0usize, 0u64, 0u64);
    loop {
        let finished = done.load(Ordering::Acquire);
        let checkpoint = set.checkpoint();
        assert!(
            checkpoint.revision() >= last_revision,
            "revision went backwards"
        );
        assert!(
            checkpoint.generation() >= last_generation,
            "generation went backwards"
        );
        last_revision = checkpoint.revision();
        last_generation = checkpoint.generation();

        let restored = IncrementalFstSet::from_checkpoint(checkpoint, None).unwrap();
        let keys: Vec<Vec<u8>> = restored.stream().unwrap().collect();
        assert_prefix_of_inserts(&keys);
        assert_eq!(restored.len().unwrap(), keys.len());
        restored_count += 1;
        if finished {
            break;
        }
    }
    writer.join().unwrap();
    eprintln!("FFQ-03 checkpoints restored during {KEYS} inserts: {restored_count}");
    assert_eq!(set.len().unwrap(), KEYS as usize);
}

#[test]
fn four_concurrent_writers_lose_no_updates() {
    let set = Arc::new(
        IncrementalFstSet::new(Some(
            FstConfigOptions::new()
                .with_rebuild_adds_count(50)
                .with_rebuild_dels_ratio(0.25),
        ))
        .unwrap(),
    );
    let writers: Vec<_> = (0..4u32)
        .map(|w| {
            let set = Arc::clone(&set);
            thread::spawn(move || {
                let mut kept = Vec::new();
                for i in 0..400u32 {
                    let key = format!("w{w}-{i:04}").into_bytes();
                    let outcome = set.insert(&key).unwrap();
                    assert!(
                        !matches!(outcome.change_type, FstChangeType::NoChange),
                        "a new key reported NoChange"
                    );
                    if i % 2 == 0 {
                        set.remove(&key).unwrap();
                    } else {
                        kept.push(key);
                    }
                }
                kept
            })
        })
        .collect();

    let mut expected: BTreeSet<Vec<u8>> = BTreeSet::new();
    for handle in writers {
        expected.extend(handle.join().unwrap());
    }
    let got: Vec<Vec<u8>> = set.stream().unwrap().collect();
    assert_eq!(got, expected.iter().cloned().collect::<Vec<_>>());
    assert_eq!(set.len().unwrap(), expected.len());
}

#[test]
fn concurrent_writes_to_one_map_key_leave_one_of_the_written_values() {
    let map = Arc::new(
        IncrementalFstMap::new(Some(FstConfigOptions::new().with_rebuild_adds_count(8))).unwrap(),
    );
    let writers: Vec<_> = (0..4u64)
        .map(|w| {
            let map = Arc::clone(&map);
            thread::spawn(move || {
                let mut written = Vec::new();
                for i in 0..500u64 {
                    let value = (w << 32) | i;
                    map.insert(b"shared", value).unwrap();
                    written.push(value);
                }
                written
            })
        })
        .collect();

    let mut all: BTreeSet<u64> = BTreeSet::new();
    for handle in writers {
        all.extend(handle.join().unwrap());
    }
    let got = map.get(b"shared").unwrap().expect("the key is present");
    assert!(all.contains(&got), "final value {got} was never written");
    assert_eq!(map.len().unwrap(), 1);
}

/// Finds a damaged base image that is admitted by `from_data` and then panics when it is read.
/// Returns `None` if the scan finds none.
fn find_base_that_panics_on_read(image: &[u8]) -> Option<Vec<u8>> {
    let panics_on_read = |bytes: Vec<u8>| -> bool {
        catch_unwind(AssertUnwindSafe(move || {
            if let Ok(damaged) = IncrementalFstSet::from_data(Some(bytes), None) {
                let _: Vec<Vec<u8>> = damaged.stream().unwrap().collect();
            }
        }))
        .is_err()
    };
    let candidates =
        (0..image.len())
            .map(|cut| image[..cut].to_vec())
            .chain((0..image.len()).step_by(3).map(|index| {
                let mut flipped = image.to_vec();
                flipped[index] ^= 0xff;
                flipped
            }));
    candidates
        .into_iter()
        .find(|bytes| panics_on_read(bytes.clone()))
}

/// Characterisation: a mutation on a set whose base is damaged panics while it plans, before it
/// changes anything. Planning reads the base for every change the buffer does not already hold
/// exactly (`plan_insert`). Decision D-03 keeps damaged bases out of qualified use. This test
/// records the behaviour, so a change to it shows up.
#[test]
fn a_panic_while_planning_a_mutation_leaves_no_change() {
    let source = IncrementalFstSet::new(Some(
        FstConfigOptions::new().with_rebuild_adds_count(usize::MAX),
    ))
    .unwrap();
    for i in 0..300u32 {
        source.insert(format!("base-{i:04}").into_bytes()).unwrap();
    }
    source.force_rebuild().unwrap();
    let image = source.checkpoint().base_bytes().to_vec();
    let damaged_bytes = find_base_that_panics_on_read(&image)
        .expect("the scan should find a damaged base that panics on read");

    let previous_hook = std::panic::take_hook();
    std::panic::set_hook(Box::new(|_| {}));

    // With a threshold of 1, the insert triggers a rebuild, which reads the damaged base.
    let damaged = IncrementalFstSet::from_data(
        Some(damaged_bytes),
        Some(FstConfigOptions::new().with_rebuild_adds_count(1)),
    )
    .unwrap();
    let insert_panicked = catch_unwind(AssertUnwindSafe(|| {
        let _ = damaged.insert(b"fresh");
    }))
    .is_err();
    // The buffer snapshot does not read the base, so it shows what the buffer holds.
    let buffered = damaged.buffers_snapshot().buffer().contains(b"fresh");
    // A read through the container does touch the damaged base, so it can panic too.
    let read_through_container = catch_unwind(AssertUnwindSafe(|| damaged.contains(b"fresh")))
        .map(|result| result.map_err(|e| e.to_string()));

    std::panic::set_hook(previous_hook);

    eprintln!(
        "FFQ-03 panic in mutation: insert panicked = {insert_panicked}, \
         change left in buffer = {buffered}, read through container = {read_through_container:?}"
    );
    assert!(insert_panicked, "the insert was expected to panic");
    assert!(
        !buffered,
        "characterisation changed: a planning-stage panic now leaves a buffer change"
    );
}

/// Every truncation of `image`, and every third byte inverted.
fn damaged_candidates(image: &[u8]) -> Vec<Vec<u8>> {
    let mut candidates: Vec<Vec<u8>> = (0..image.len()).map(|cut| image[..cut].to_vec()).collect();
    for index in (0..image.len()).step_by(3) {
        let mut flipped = image.to_vec();
        flipped[index] ^= 0xff;
        candidates.push(flipped);
    }
    candidates
}

/// Builds a set from `bytes` with a threshold of 1 and inserts `probe`. Returns whether the
/// insert panicked and whether the buffer holds `probe` afterwards. `None` means `from_data`
/// rejected the bytes.
fn insert_outcome(bytes: Vec<u8>, probe: &[u8]) -> Option<(bool, bool)> {
    let set = IncrementalFstSet::from_data(
        Some(bytes),
        Some(FstConfigOptions::new().with_rebuild_adds_count(1)),
    )
    .ok()?;
    let panicked = catch_unwind(AssertUnwindSafe(|| {
        let _ = set.insert(probe);
    }))
    .is_err();
    let buffered = set.buffers_snapshot().buffer().contains(probe);
    Some((panicked, buffered))
}

/// Scans damaged bases for a panic after a buffer change, which is the case the code reading
/// suggests is possible: planning reads only the key being changed, so a body can pass planning
/// and then fail the full merge in the rebuild that follows. The scan counts each class rather
/// than asserting that one exists. The result goes in the FFQ-03 receipt.
#[test]
fn rebuild_stage_panics_are_classified_for_damaged_bases() {
    let source = IncrementalFstSet::new(Some(
        FstConfigOptions::new().with_rebuild_adds_count(usize::MAX),
    ))
    .unwrap();
    for i in 0..300u32 {
        source.insert(format!("base-{i:04}").into_bytes()).unwrap();
    }
    source.force_rebuild().unwrap();
    let image = source.checkpoint().base_bytes().to_vec();
    let probes: [&[u8]; 3] = [b"a-new", b"mid-new", b"zzz-new"];

    let previous_hook = std::panic::take_hook();
    std::panic::set_hook(Box::new(|_| {}));
    let mut counts: BTreeMap<&'static str, usize> = BTreeMap::new();
    for candidate in damaged_candidates(&image) {
        for probe in probes {
            let class = match insert_outcome(candidate.clone(), probe) {
                None => "header_rejected",
                Some((true, false)) => "panic_during_planning_no_change",
                Some((true, true)) => "panic_after_buffer_change",
                Some((false, _)) => "no_panic",
            };
            *counts.entry(class).or_insert(0) += 1;
        }
    }
    std::panic::set_hook(previous_hook);

    let total: usize = counts.values().sum();
    eprintln!("FFQ-03 rebuild-stage scan: {total} inserts, {counts:?}");
    assert_eq!(total, damaged_candidates(&image).len() * probes.len());
}

/// Contention profile. Only completion is asserted. Numbers are reported and read in release.
#[test]
fn contention_profile_one_writer_alone_and_with_four_readers() {
    const OPS: u32 = 20_000;
    let run = |readers: usize| -> (f64, f64) {
        let set = Arc::new(
            IncrementalFstSet::new(Some(
                FstConfigOptions::new().with_rebuild_adds_count(10_000),
            ))
            .unwrap(),
        );
        let done = Arc::new(AtomicBool::new(false));
        let reader_handles: Vec<_> = (0..readers)
            .map(|_| {
                let set = Arc::clone(&set);
                let done = Arc::clone(&done);
                thread::spawn(move || {
                    let mut probes = 0u64;
                    while !done.load(Ordering::Acquire) {
                        let _ = set.contains(b"p00000");
                        probes += 1;
                    }
                    probes
                })
            })
            .collect();
        let start = Instant::now();
        for i in 0..OPS {
            set.insert(key(i)).unwrap();
        }
        let writes_per_sec = f64::from(OPS) / start.elapsed().as_secs_f64();
        done.store(true, Ordering::Release);
        let probes: u64 = reader_handles.into_iter().map(|h| h.join().unwrap()).sum();
        let reads_per_sec = probes as f64 / start.elapsed().as_secs_f64();
        (writes_per_sec, reads_per_sec)
    };
    let (alone, _) = run(0);
    let (with_readers, reads) = run(4);
    eprintln!(
        "FFQ-03 contention: writes alone {alone:.0}/s; writes with 4 readers {with_readers:.0}/s; \
         reader probes {reads:.0}/s total"
    );
    assert!(alone > 0.0 && with_readers > 0.0);
}
