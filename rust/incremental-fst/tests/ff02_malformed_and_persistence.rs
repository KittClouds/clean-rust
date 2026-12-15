//! FFQ-02 persistence, recovery and malformed-input tests.
//!
//! The consumer persistence route stores the base bytes from `checkpoint().base_bytes()` and
//! the buffer through serde. Restore calls `from_data` with `with_initial_buffer`. The buffer
//! passes the serde validator. The base is checked only for its FST header (F14).
//!
//! The file asks three questions:
//! 1. Does that route restore exactly what was saved?
//! 2. Does every buffer the validator accepts build a container that is internally consistent?
//! 3. What does a damaged base image do? Those images are classified and counted, not asserted
//!    away. The counts are evidence for decision D-03.

#![cfg(feature = "serde")]

use incremental_fst::fst::automaton::Automaton;
use incremental_fst::{
    CompactArenaMap, CompactArenaSet, FstConfigOptions, IncrementalFstError, IncrementalFstMap,
    IncrementalFstSet,
};
use std::collections::{BTreeMap, BTreeSet};
use std::panic::{catch_unwind, AssertUnwindSafe};

/// Matches keys that start with a byte prefix. Accepts arbitrary bytes.
#[derive(Clone)]
struct BytePrefix(Vec<u8>);

impl Automaton for BytePrefix {
    type State = Option<usize>;

    fn start(&self) -> Option<usize> {
        Some(0)
    }

    fn is_match(&self, state: &Option<usize>) -> bool {
        matches!(state, Some(n) if *n == self.0.len())
    }

    fn can_match(&self, state: &Option<usize>) -> bool {
        state.is_some()
    }

    fn will_always_match(&self, state: &Option<usize>) -> bool {
        self.is_match(state)
    }

    fn accept(&self, state: &Option<usize>, byte: u8) -> Option<usize> {
        match *state {
            Some(n) if n < self.0.len() && self.0[n] == byte => Some(n + 1),
            Some(n) if n == self.0.len() => Some(n),
            _ => None,
        }
    }
}

/// Thresholds that keep additions in the buffer: no automatic rebuild, and the deletion trigger
/// is unreachable (ratio above 1).
fn keep_buffer() -> FstConfigOptions {
    FstConfigOptions::new()
        .with_rebuild_adds_count(usize::MAX)
        .with_rebuild_dels_ratio(10.0)
}

/// Saves a set the way a consumer does: base bytes, then the buffer through serde.
fn save_set(set: &IncrementalFstSet) -> (Vec<u8>, Vec<u8>) {
    let checkpoint = set.checkpoint();
    let base = checkpoint.base_bytes().to_vec();
    let buffer = serde_json::to_vec(checkpoint.buffer()).expect("serialise set buffer");
    (base, buffer)
}

/// Restores a set the way a consumer does. The buffer goes through the validator.
fn load_set(base: Vec<u8>, buffer: &[u8]) -> Result<IncrementalFstSet, String> {
    let buffer: CompactArenaSet = serde_json::from_slice(buffer).map_err(|e| e.to_string())?;
    IncrementalFstSet::from_data(
        Some(base),
        Some(FstConfigOptions::new().with_initial_buffer(buffer)),
    )
    .map_err(|e| e.to_string())
}

fn save_map(map: &IncrementalFstMap) -> (Vec<u8>, Vec<u8>) {
    let checkpoint = map.checkpoint();
    let base = checkpoint.base_bytes().to_vec();
    let buffer = serde_json::to_vec(checkpoint.buffer()).expect("serialise map buffer");
    (base, buffer)
}

fn load_map(base: Vec<u8>, buffer: &[u8]) -> Result<IncrementalFstMap, String> {
    let buffer: CompactArenaMap = serde_json::from_slice(buffer).map_err(|e| e.to_string())?;
    IncrementalFstMap::from_data(
        Some(base),
        Some(FstConfigOptions::new().with_initial_map_buffer(buffer)),
    )
    .map_err(|e| e.to_string())
}

#[test]
fn consumer_route_restores_a_set_with_pending_additions_and_tombstones() {
    let set = IncrementalFstSet::new(Some(keep_buffer())).unwrap();
    let mut model: BTreeSet<Vec<u8>> = BTreeSet::new();
    for i in 0..500u32 {
        let key = format!("key-{i:04}").into_bytes();
        set.insert(&key).unwrap();
        model.insert(key);
    }
    set.force_rebuild().unwrap();
    for i in (0..500u32).step_by(3) {
        let key = format!("key-{i:04}").into_bytes();
        set.remove(&key).unwrap();
        model.remove(&key);
    }
    for i in 500..560u32 {
        let key = format!("key-{i:04}").into_bytes();
        set.insert(&key).unwrap();
        model.insert(key);
    }

    let (base, buffer) = save_set(&set);
    let mut restored = load_set(base, &buffer).unwrap();
    // Save and restore twice more: a second round trip must not drift.
    for _ in 0..2 {
        let (base, buffer) = save_set(&restored);
        restored = load_set(base, &buffer).unwrap();
    }

    let got: Vec<Vec<u8>> = restored.stream().unwrap().collect();
    let want: Vec<Vec<u8>> = model.iter().cloned().collect();
    assert_eq!(got, want);
    assert_eq!(restored.len().unwrap(), model.len());
    for key in &model {
        assert!(restored.contains(key).unwrap());
    }
    assert!(!restored.contains(b"key-0000").unwrap());
}

#[test]
fn consumer_route_restores_a_map_with_full_range_values_overrides_and_removals() {
    let map = IncrementalFstMap::new(Some(keep_buffer())).unwrap();
    let mut model: BTreeMap<Vec<u8>, u64> = BTreeMap::new();
    let values = [0u64, 1, 1 << 32, 1 << 63, u64::MAX];
    for i in 0..300usize {
        let key = format!("m-{i:03}").into_bytes();
        let value = values[i % values.len()];
        map.insert(key.clone(), value).unwrap();
        model.insert(key, value);
    }
    map.force_rebuild().unwrap();
    for i in (0..300usize).step_by(4) {
        let key = format!("m-{i:03}").into_bytes();
        let value = values[(i + 2) % values.len()].wrapping_sub(1);
        map.insert(key.clone(), value).unwrap();
        model.insert(key, value);
    }
    for i in (1..300usize).step_by(5) {
        let key = format!("m-{i:03}").into_bytes();
        map.remove(&key).unwrap();
        model.remove(&key);
    }

    let (base, buffer) = save_map(&map);
    let restored = load_map(base, &buffer).unwrap();

    let got: Vec<(Vec<u8>, u64)> = restored.stream().unwrap().collect();
    let want: Vec<(Vec<u8>, u64)> = model.iter().map(|(k, v)| (k.clone(), *v)).collect();
    assert_eq!(got, want);
    assert_eq!(restored.len().unwrap(), model.len());
}

#[test]
fn a_checkpoint_restores_the_state_at_the_moment_it_was_taken() {
    let set =
        IncrementalFstSet::new(Some(FstConfigOptions::new().with_rebuild_adds_count(4))).unwrap();
    for key in ["ant", "bee", "cat", "dog", "eel", "fox"] {
        set.insert(key.as_bytes()).unwrap();
    }
    let expected: Vec<Vec<u8>> = set.stream().unwrap().collect();
    let checkpoint = set.checkpoint();

    // Change the container after the checkpoint, through rebuilds and removals.
    set.insert(b"gnu").unwrap();
    set.remove(b"ant").unwrap();
    set.force_rebuild().unwrap();
    set.insert(b"hen").unwrap();

    let restored = IncrementalFstSet::from_checkpoint(checkpoint, None).unwrap();
    assert_eq!(restored.stream().unwrap().collect::<Vec<_>>(), expected);
    assert!(restored.contains(b"ant").unwrap());
    assert!(!restored.contains(b"gnu").unwrap());
    assert!(!restored.contains(b"hen").unwrap());
}

#[test]
fn keys_longer_than_the_admitted_length_round_trip_because_the_crate_sets_no_key_limit() {
    // The 256-byte bound is the consumer's admission rule (FFQ contract section 1). The crate
    // sets no key length of its own. These lengths check that it stays correct beyond the bound.
    let set = IncrementalFstSet::new(Some(keep_buffer())).unwrap();
    let keys: Vec<Vec<u8>> = [1_024usize, 65_536]
        .iter()
        .enumerate()
        .map(|(tag, &len)| {
            std::iter::once(tag as u8)
                .chain((1..len).map(|i| (i * 131 % 251) as u8))
                .collect()
        })
        .collect();
    for key in &keys {
        set.insert(key).unwrap();
    }
    set.force_rebuild().unwrap();
    let tail = b"tail".to_vec();
    set.insert(&tail).unwrap();

    let (base, buffer) = save_set(&set);
    let restored = load_set(base, &buffer).unwrap();
    for key in keys.iter().chain(std::iter::once(&tail)) {
        assert!(restored.contains(key).unwrap());
    }
    assert_eq!(restored.len().unwrap(), 3);
    let found = restored
        .search(BytePrefix(keys[0][..512].to_vec()))
        .unwrap();
    assert_eq!(found, vec![keys[0].clone()]);
}

#[test]
fn invalid_thresholds_are_rejected_by_every_constructor_that_takes_options() {
    let invalid: [fn() -> FstConfigOptions; 4] = [
        || FstConfigOptions::new().with_rebuild_dels_ratio(f32::NAN),
        || FstConfigOptions::new().with_rebuild_dels_ratio(f32::INFINITY),
        || FstConfigOptions::new().with_rebuild_dels_ratio(-0.25),
        || FstConfigOptions::new().with_rebuild_adds_count(0),
    ];
    for make in invalid {
        assert!(matches!(
            IncrementalFstSet::new(Some(make())),
            Err(IncrementalFstError::InvalidConfig(_))
        ));
        assert!(matches!(
            IncrementalFstMap::new(Some(make())),
            Err(IncrementalFstError::InvalidConfig(_))
        ));
        assert!(matches!(
            IncrementalFstSet::from_data(None, Some(make())),
            Err(IncrementalFstError::InvalidConfig(_))
        ));
        assert!(matches!(
            IncrementalFstMap::from_data(None, Some(make())),
            Err(IncrementalFstError::InvalidConfig(_))
        ));
        let set = IncrementalFstSet::new(None).unwrap();
        assert!(matches!(
            IncrementalFstSet::from_checkpoint(set.checkpoint(), Some(make())),
            Err(IncrementalFstError::InvalidConfig(_))
        ));
    }
}

#[test]
fn boundary_thresholds_are_accepted() {
    for options in [
        FstConfigOptions::new().with_rebuild_dels_ratio(0.0),
        FstConfigOptions::new().with_rebuild_dels_ratio(10.0),
        FstConfigOptions::new().with_rebuild_adds_count(1),
    ] {
        IncrementalFstSet::new(Some(options)).unwrap();
    }
}

enum Verdict {
    Rejected,
    Consistent,
    Inconsistent(String),
}

/// Checks the invariants any working container must hold, whatever buffer produced it.
fn set_is_consistent(set: &IncrementalFstSet) -> Result<(), String> {
    let keys: Vec<Vec<u8>> = set.stream().map_err(|e| e.to_string())?.collect();
    if keys.windows(2).any(|pair| pair[0] >= pair[1]) {
        return Err("stream is not strictly increasing".into());
    }
    let len = set.len().map_err(|e| e.to_string())?;
    if len != keys.len() {
        return Err(format!("len {len} disagrees with stream {}", keys.len()));
    }
    for key in &keys {
        if !set.contains(key).map_err(|e| e.to_string())? {
            return Err(format!("streamed key {key:?} is not contained"));
        }
    }
    let all = set
        .search(BytePrefix(Vec::new()))
        .map_err(|e| e.to_string())?;
    if all != keys {
        return Err("empty-prefix search disagrees with the stream".into());
    }
    Ok(())
}

fn map_is_consistent(map: &IncrementalFstMap) -> Result<(), String> {
    let entries: Vec<(Vec<u8>, u64)> = map.stream().map_err(|e| e.to_string())?.collect();
    if entries.windows(2).any(|pair| pair[0].0 >= pair[1].0) {
        return Err("stream is not strictly increasing".into());
    }
    let len = map.len().map_err(|e| e.to_string())?;
    if len != entries.len() {
        return Err(format!("len {len} disagrees with stream {}", entries.len()));
    }
    for (key, value) in &entries {
        if map.get(key).map_err(|e| e.to_string())? != Some(*value) {
            return Err(format!("get disagrees with the stream for {key:?}"));
        }
    }
    let all = map
        .search(BytePrefix(Vec::new()))
        .map_err(|e| e.to_string())?;
    if all != entries {
        return Err("empty-prefix search disagrees with the stream".into());
    }
    Ok(())
}

/// Every truncation and several single-byte changes of a valid buffer are tried. If the validator
/// accepts a candidate, the container it builds must be internally consistent, and nothing may
/// panic on the way.
#[test]
fn every_buffer_the_validator_accepts_gives_an_internally_consistent_set() {
    let set = IncrementalFstSet::new(Some(keep_buffer())).unwrap();
    for key in ["alpha", "beta", "delta", "gamma"] {
        set.insert(key.as_bytes()).unwrap();
    }
    set.force_rebuild().unwrap();
    set.remove(b"beta").unwrap();
    set.insert(b"zeta").unwrap();
    let (base, buffer) = save_set(&set);

    let mut candidates: Vec<Vec<u8>> = (0..buffer.len())
        .map(|cut| buffer[..cut].to_vec())
        .collect();
    for index in 0..buffer.len() {
        for byte in [
            0x00u8,
            0x7f,
            0x80,
            0xff,
            buffer[index] ^ 0x01,
            buffer[index] ^ 0x20,
        ] {
            let mut candidate = buffer.clone();
            candidate[index] = byte;
            candidates.push(candidate);
        }
    }

    let (mut rejected, mut accepted) = (0usize, 0usize);
    let mut failures: Vec<String> = Vec::new();
    for candidate in &candidates {
        let base = base.clone();
        let candidate = candidate.clone();
        let outcome = catch_unwind(AssertUnwindSafe(move || match load_set(base, &candidate) {
            Err(_) => Verdict::Rejected,
            Ok(restored) => match set_is_consistent(&restored) {
                Ok(()) => Verdict::Consistent,
                Err(reason) => Verdict::Inconsistent(reason),
            },
        }));
        match outcome {
            Err(_) => failures.push("panicked".to_string()),
            Ok(Verdict::Rejected) => rejected += 1,
            Ok(Verdict::Consistent) => accepted += 1,
            Ok(Verdict::Inconsistent(reason)) => failures.push(reason),
        }
    }
    eprintln!(
        "FFQ-02 set buffer candidates: {} tried, {rejected} rejected, {accepted} accepted and consistent, {} failed",
        candidates.len(),
        failures.len()
    );
    assert!(
        failures.is_empty(),
        "{} candidates failed; first: {:?}",
        failures.len(),
        failures.first()
    );
    assert!(
        rejected > 0 && accepted > 0,
        "rejected {rejected}, accepted {accepted}"
    );
}

#[test]
fn every_buffer_the_validator_accepts_gives_an_internally_consistent_map() {
    let map = IncrementalFstMap::new(Some(keep_buffer())).unwrap();
    for (key, value) in [
        ("alpha", 1u64),
        ("beta", u64::MAX),
        ("delta", 1 << 63),
        ("gamma", 0),
    ] {
        map.insert(key.as_bytes(), value).unwrap();
    }
    map.force_rebuild().unwrap();
    map.insert(b"beta", 7).unwrap();
    map.remove(b"delta").unwrap();
    map.insert(b"zeta", 42).unwrap();
    let (base, buffer) = save_map(&map);

    let mut candidates: Vec<Vec<u8>> = (0..buffer.len())
        .map(|cut| buffer[..cut].to_vec())
        .collect();
    for index in 0..buffer.len() {
        for byte in [
            0x00u8,
            0x7f,
            0x80,
            0xff,
            buffer[index] ^ 0x01,
            buffer[index] ^ 0x20,
        ] {
            let mut candidate = buffer.clone();
            candidate[index] = byte;
            candidates.push(candidate);
        }
    }

    let (mut rejected, mut accepted) = (0usize, 0usize);
    let mut failures: Vec<String> = Vec::new();
    for candidate in &candidates {
        let base = base.clone();
        let candidate = candidate.clone();
        let outcome = catch_unwind(AssertUnwindSafe(move || match load_map(base, &candidate) {
            Err(_) => Verdict::Rejected,
            Ok(restored) => match map_is_consistent(&restored) {
                Ok(()) => Verdict::Consistent,
                Err(reason) => Verdict::Inconsistent(reason),
            },
        }));
        match outcome {
            Err(_) => failures.push("panicked".to_string()),
            Ok(Verdict::Rejected) => rejected += 1,
            Ok(Verdict::Consistent) => accepted += 1,
            Ok(Verdict::Inconsistent(reason)) => failures.push(reason),
        }
    }
    eprintln!(
        "FFQ-02 map buffer candidates: {} tried, {rejected} rejected, {accepted} accepted and consistent, {} failed",
        candidates.len(),
        failures.len()
    );
    assert!(
        failures.is_empty(),
        "{} candidates failed; first: {:?}",
        failures.len(),
        failures.first()
    );
    assert!(
        rejected > 0 && accepted > 0,
        "rejected {rejected}, accepted {accepted}"
    );
}

/// Stops a corrupt base from running forever when it is read.
const STREAM_CAP: usize = 4_096;

/// Classifies one damaged base image. Every candidate lands in exactly one class.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Damage {
    HeaderRejected,
    Panicked,
    QueryError,
    Runaway,
    Identical,
    SilentlyWrong,
}

fn classify_damage(bytes: Vec<u8>, original: &[Vec<u8>]) -> Damage {
    let Ok(damaged) = IncrementalFstSet::from_data(Some(bytes), None) else {
        return Damage::HeaderRejected;
    };
    let Ok(stream) = damaged.stream() else {
        return Damage::QueryError;
    };
    let keys: Vec<Vec<u8>> = stream.take(STREAM_CAP + 1).collect();
    if keys.len() > STREAM_CAP {
        Damage::Runaway
    } else if keys == original {
        Damage::Identical
    } else {
        Damage::SilentlyWrong
    }
}

/// `from_data` checks only the FST header (F14), so a damaged body can pass admission. This test
/// records what each kind of damage does and asserts only that every candidate is classified.
/// The counts are the evidence for decision D-03.
#[test]
fn damaged_base_images_are_classified() {
    let set = IncrementalFstSet::new(Some(keep_buffer())).unwrap();
    let mut original: Vec<Vec<u8>> = Vec::new();
    for i in 0..300u32 {
        let key = format!("base-{i:04}").into_bytes();
        set.insert(&key).unwrap();
        original.push(key);
    }
    set.force_rebuild().unwrap();
    let image = set.checkpoint().base_bytes().to_vec();

    let mut candidates: Vec<Vec<u8>> = (0..image.len()).map(|cut| image[..cut].to_vec()).collect();
    for index in (0..image.len()).step_by(3) {
        let mut flipped = image.clone();
        flipped[index] ^= 0xff;
        candidates.push(flipped);
    }

    let previous_hook = std::panic::take_hook();
    std::panic::set_hook(Box::new(|_| {}));
    let mut counts: BTreeMap<String, usize> = BTreeMap::new();
    for candidate in &candidates {
        let bytes = candidate.clone();
        let want = original.clone();
        let class = match catch_unwind(AssertUnwindSafe(move || classify_damage(bytes, &want))) {
            Ok(class) => class,
            Err(_) => Damage::Panicked,
        };
        *counts.entry(format!("{class:?}")).or_insert(0) += 1;
    }
    std::panic::set_hook(previous_hook);

    let total: usize = counts.values().sum();
    eprintln!(
        "FFQ-02 damaged base images: {total} candidates, {counts:?} (base {} bytes, {} keys)",
        image.len(),
        original.len()
    );
    assert_eq!(
        total,
        candidates.len(),
        "every candidate must be classified"
    );
}
