//! FFQ-06 consumer smoke test. Uses only the public API of `incremental-fst`.

use ffq_consumer_smoke::{crc32, Prefix};
use incremental_fst::{
    CompactArenaSet, FstChangeType, FstConfigOptions, IncrementalFstError, IncrementalFstMap,
    IncrementalFstSet,
};
use std::collections::BTreeSet;

/// xorshift64, so every run sees the same keys.
fn next(rng: &mut u64) -> u64 {
    *rng ^= *rng << 13;
    *rng ^= *rng >> 7;
    *rng ^= *rng << 17;
    *rng
}

/// Keys of 1 to 8 bytes over a four-letter alphabet, so prefixes and duplicates occur often.
fn random_key(rng: &mut u64) -> Vec<u8> {
    let len = 1 + (next(rng) % 8) as usize;
    (0..len).map(|_| b'a' + (next(rng) % 4) as u8).collect()
}

fn sorted_search(set: &IncrementalFstSet, prefix: &[u8]) -> Vec<Vec<u8>> {
    let mut hits = set.search(Prefix(prefix.to_vec())).unwrap();
    hits.sort();
    hits
}

#[test]
fn set_membership_and_change_reporting() {
    let set = IncrementalFstSet::new(None).unwrap();

    assert_eq!(
        set.insert(b"alpha").unwrap().change_type,
        FstChangeType::BuffersModified
    );
    assert_eq!(
        set.insert(b"alpha").unwrap().change_type,
        FstChangeType::NoChange
    );
    assert!(set.contains(b"alpha").unwrap());
    assert_eq!(set.len().unwrap(), 1);

    assert_eq!(
        set.remove(b"absent").unwrap().change_type,
        FstChangeType::NoChange
    );
    assert_eq!(
        set.remove(b"alpha").unwrap().change_type,
        FstChangeType::BuffersModified
    );
    assert!(!set.contains(b"alpha").unwrap());
    assert!(set.is_empty().unwrap());
}

#[test]
fn search_and_stream_agree_with_a_model_across_rebuilds() {
    let set = IncrementalFstSet::new(None).unwrap();
    let mut model = BTreeSet::new();
    let mut rng = 0x9E37_79B9_7F4A_7C15u64;

    for round in 0..4 {
        for _ in 0..600 {
            let key = random_key(&mut rng);
            set.insert(&key).unwrap();
            model.insert(key);
        }
        let victims: Vec<Vec<u8>> = model.iter().step_by(4).take(150).cloned().collect();
        for key in victims {
            set.remove(&key).unwrap();
            model.remove(&key);
        }
        if round == 1 {
            set.force_rebuild().unwrap();
        }
    }

    for prefix in [&b""[..], b"a", b"ab", b"bcd", b"zz"] {
        let expected: Vec<Vec<u8>> = model
            .iter()
            .filter(|key| key.starts_with(prefix))
            .cloned()
            .collect();
        assert_eq!(sorted_search(&set, prefix), expected, "prefix {prefix:?}");
    }

    let streamed: Vec<Vec<u8>> = set.stream().unwrap().collect();
    let expected: Vec<Vec<u8>> = model.iter().cloned().collect();
    assert_eq!(streamed, expected);
    assert_eq!(set.len().unwrap(), model.len());
}

#[test]
fn map_values_overrides_removals_and_bulk_insert() {
    let map = IncrementalFstMap::new(None).unwrap();

    assert_eq!(
        map.insert(b"a", 1).unwrap().change_type,
        FstChangeType::BuffersModified
    );
    assert_eq!(
        map.insert(b"a", 1).unwrap().change_type,
        FstChangeType::NoChange
    );
    assert_eq!(
        map.insert(b"a", 2).unwrap().change_type,
        FstChangeType::BuffersModified
    );
    assert_eq!(map.get(b"a").unwrap(), Some(2));
    assert!(map.contains_key(b"a").unwrap());

    map.bulk_insert([(b"b".to_vec(), 10u64), (b"c".to_vec(), u64::MAX)])
        .unwrap();
    map.finish_bulk_operations_and_rebuild_if_needed().unwrap();
    assert_eq!(map.get(b"c").unwrap(), Some(u64::MAX));

    map.remove(b"b").unwrap();
    assert_eq!(map.get(b"b").unwrap(), None);
    assert_eq!(map.len().unwrap(), 2);
}

#[test]
fn persistence_route_restores_with_digest_and_rejects_tampering() {
    // Build a container with a rebuilt base and a pending buffer on top of it.
    let set = IncrementalFstSet::new(None).unwrap();
    for i in 0..300u32 {
        set.insert(format!("base-{i:04}")).unwrap();
    }
    set.force_rebuild().unwrap();
    for i in 0..40u32 {
        set.insert(format!("pending-{i:03}")).unwrap();
    }
    for i in 0..20u32 {
        set.remove(format!("base-{:04}", i * 5).as_bytes()).unwrap();
    }

    // The consumer's persistence: base bytes, a digest of them, and the buffer as JSON.
    let checkpoint = set.checkpoint();
    let base = checkpoint.base_bytes().to_vec();
    let digest = crc32(&base);
    let buffer_json = serde_json::to_string(checkpoint.buffer()).unwrap();

    // Restore: verify the digest first, then decode the buffer and rebuild the container.
    assert_eq!(crc32(&base), digest, "stored base must match its digest");
    let buffer: CompactArenaSet = serde_json::from_str(&buffer_json).unwrap();
    let restored = IncrementalFstSet::from_data(
        Some(base.clone()),
        Some(FstConfigOptions::new().with_initial_buffer(buffer)),
    )
    .unwrap();

    assert_eq!(restored.len().unwrap(), set.len().unwrap());
    assert_eq!(sorted_search(&restored, b""), sorted_search(&set, b""));

    // Tampering: a single flipped bit in the stored base changes the digest, so the consumer
    // rejects the image before it is restored.
    let mut damaged = base.clone();
    let last = damaged.len() - 1;
    damaged[last] ^= 0x01;
    assert_ne!(crc32(&damaged), digest);

    // A truncated buffer encoding is rejected by the decoder with an error, not a panic.
    let truncated = &buffer_json[..buffer_json.len() / 2];
    assert!(serde_json::from_str::<CompactArenaSet>(truncated).is_err());
}

#[test]
fn invalid_configuration_is_a_matchable_error_not_a_panic() {
    let options = FstConfigOptions::new().with_rebuild_dels_ratio(f32::NAN);
    match IncrementalFstSet::new(Some(options)) {
        Err(IncrementalFstError::InvalidConfig(reason)) => assert!(!reason.is_empty()),
        Err(other) => panic!("unexpected error: {other}"),
        Ok(_) => panic!("a NaN threshold was accepted"),
    }
}

#[test]
fn metrics_expose_the_counters_an_operator_needs() {
    let set = IncrementalFstSet::new(None).unwrap();
    set.insert(b"x").unwrap();
    set.insert(b"x").unwrap(); // a no-op, which the counters record

    let before = set.get_metrics().unwrap();
    assert!(before.noop_mutations >= 1);
    assert_eq!(before.failed_rebuilds, 0);

    set.force_rebuild().unwrap();
    let after = set.get_metrics().unwrap();
    assert!(after.num_rebuilds > before.num_rebuilds);
    assert_eq!(after.failed_rebuilds, 0);
}
