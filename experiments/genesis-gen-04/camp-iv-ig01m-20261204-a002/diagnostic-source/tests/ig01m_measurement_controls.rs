#![cfg(all(feature = "ig01m_instrumentation", feature = "idx_p2", feature = "idx_counters"))]

use std::alloc::{GlobalAlloc, Layout, System};
use std::sync::atomic::{AtomicI64, AtomicU64, Ordering};

use gen_engine::ig01m_instrumentation::{
    replay_exact_key_reuse, verify_source_identity, with_access_trace, AccessEventRecordV1,
    PinnedSourceIdentity,
};
use gen_engine::direct_runtime::DensePos;
use gen_engine::pos_store::{NestedIdx, NestedNs, PosLayout, StreamIdx, NS_COUNT};

struct TestAllocator;
static LIVE_BYTES: AtomicI64 = AtomicI64::new(0);
static PEAK_BYTES: AtomicI64 = AtomicI64::new(0);
static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static REALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static DEALLOC_CALLS: AtomicU64 = AtomicU64::new(0);

fn raise_peak(value: i64) {
    let mut old = PEAK_BYTES.load(Ordering::Relaxed);
    while value > old {
        match PEAK_BYTES.compare_exchange_weak(old, value, Ordering::Relaxed, Ordering::Relaxed) {
            Ok(_) => break,
            Err(now) => old = now,
        }
    }
}

unsafe impl GlobalAlloc for TestAllocator {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let ptr = System.alloc(layout);
        if !ptr.is_null() { ALLOC_CALLS.fetch_add(1, Ordering::Relaxed); let now = LIVE_BYTES.fetch_add(layout.size() as i64, Ordering::Relaxed) + layout.size() as i64; raise_peak(now); }
        ptr
    }
    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        let ptr = System.alloc_zeroed(layout);
        if !ptr.is_null() { ALLOC_CALLS.fetch_add(1, Ordering::Relaxed); let now = LIVE_BYTES.fetch_add(layout.size() as i64, Ordering::Relaxed) + layout.size() as i64; raise_peak(now); }
        ptr
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        let out = System.realloc(ptr, layout, new_size);
        if !out.is_null() { REALLOC_CALLS.fetch_add(1, Ordering::Relaxed); let now = LIVE_BYTES.fetch_add(new_size as i64 - layout.size() as i64, Ordering::Relaxed) + new_size as i64 - layout.size() as i64; raise_peak(now); }
        out
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        DEALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
        LIVE_BYTES.fetch_sub(layout.size() as i64, Ordering::Relaxed);
        System.dealloc(ptr, layout);
    }
}

#[global_allocator]
static GLOBAL: TestAllocator = TestAllocator;

fn one_stream() -> StreamIdx {
    let mut ns: [NestedNs; NS_COUNT] = std::array::from_fn(|_| NestedNs::default());
    ns[0].dir = vec![vec![(2, 0, 1), (5, 1, 2), (9, 3, 0)]];
    ns[0].pool = vec![
        DensePos { field: 0, pos: 3, seg: 1 },
        DensePos { field: 1, pos: 4, seg: 1 },
        DensePos { field: 1, pos: 4, seg: 1 },
    ];
    StreamIdx::from_nested(&NestedIdx { ns }).unwrap()
}

#[test]
fn ig01m_independent_measurement_controls() {
    // Independent encoder oracle: count=3; keys 2,5,9; exact span bytes are pinned below.
    let stream = one_stream();
    let expected = [3, 2, 3, 1, 12, 2, 3, 5, 2, 17, 2, 1, 0, 4, 1, 0];
    assert_eq!(&stream.bytes[..expected.len()], &expected);
    let geometry = stream.ig01m_geometry().unwrap();
    let row = &geometry[0];
    assert_eq!((row.stream_start, row.stream_end, row.encoded_stream_bytes), (0, 16, 16));
    assert_eq!(row.spans.iter().map(|span| span.term_id).collect::<Vec<_>>(), vec![2, 5, 9]);
    assert_eq!(row.spans.iter().map(|span| span.payload_width_bytes).collect::<Vec<_>>(), vec![3, 5, 1]);
    assert_eq!(row.spans[1].occurrence_count, 2);
    assert!(!row.empty_stream);
    assert!(geometry[1].empty_stream);

    // The larger synthetic stream supplies positive restart opportunities at every interval.
    let mut ns: [NestedNs; NS_COUNT] = std::array::from_fn(|_| NestedNs::default());
    ns[0].dir = vec![(1..=40).map(|tid| (tid, tid - 1, 1)).collect()];
    ns[0].pool = (0..40).map(|i| DensePos { field: 0, pos: i as u32, seg: 0 }).collect();
    let restart_stream = StreamIdx::from_nested(&NestedIdx { ns }).unwrap();
    let restart_row = &restart_stream.ig01m_geometry().unwrap()[0];
    for interval in [8usize, 16, 32] {
        let points = restart_row.restart_points.iter().filter(|point| point.interval_spans == interval).collect::<Vec<_>>();
        assert_eq!(points.len(), 40 / interval - 1);
        assert!(points.iter().all(|point| point.independent_suffix_replay_matches && point.restart_state_width_bytes == 12));
        let point = points[0];
        let suffix = restart_row.spans[point.resume_span_index..].iter().map(|span| span.term_id).collect::<Vec<_>>();
        assert!(restart_stream.ig01m_validate_restart_state(0, 0, point.absolute_byte_offset, point.previous_term_id, point.remaining_span_count, &suffix));
        assert!(!restart_stream.ig01m_validate_restart_state(0, 0, point.absolute_byte_offset, point.previous_term_id.wrapping_add(1), point.remaining_span_count, &suffix));
    }

    // Exact requested-key trace, valid miss, full enumeration, count-only access and counter reconciliation.
    gen_engine::pos_store::counters::reset();
    let (result, events) = with_access_trace(|| {
        let mut scratch = Vec::new();
        assert_eq!(stream.occ(0, 0, 5, &mut scratch).unwrap().len(), 2);
        assert_eq!(stream.occ(0, 0, 5, &mut scratch).unwrap().len(), 2);
        assert!(stream.occ(0, 0, 8, &mut scratch).unwrap().is_empty());
        assert_eq!(stream.occ(0, 0, 2, &mut scratch).unwrap()[0], DensePos { field: 0, pos: 3, seg: 1 });
        let mut keys = Vec::new();
        stream.for_each_span(0, 0, &mut scratch, &mut |key, _| keys.push(key)).unwrap();
        assert_eq!(keys, vec![2, 5, 9]);
        assert_eq!(stream.span_count(0, 0, 9), 0);
        assert_eq!(stream.occ(99, 0, 1, &mut scratch), Err(gen_engine::pos_store::CodecError::NamespaceMissing));
        assert_eq!(stream.occ(0, 1, 1, &mut scratch), Err(gen_engine::pos_store::CodecError::DocumentMissing));
    });
    let _ = result;
    let [spans, occurrences, payload_bytes, directory_steps] = gen_engine::pos_store::counters::snapshot();
    assert_eq!((spans, occurrences, payload_bytes, directory_steps), (6, 8, 22, 14));
    assert_eq!(events.len(), 8);
    assert_eq!(events.iter().map(|event| event.term_key).collect::<Vec<_>>(), vec![Some(5), Some(5), Some(8), Some(2), None, Some(9), Some(1), Some(1)]);
    assert_eq!(events.iter().map(|event| event.outcome).collect::<Vec<_>>(), vec!["hit", "hit", "miss", "hit", "complete", "hit", "unsupported", "unsupported"]);
    assert_eq!(events.iter().map(|event| event.headers_visited).sum::<u64>(), directory_steps);
    assert_eq!(events.iter().map(|event| event.block_headers_visited).sum::<u64>(), 6);
    assert_eq!(events.iter().map(|event| event.payload_bytes_handed_to_decoder).sum::<u64>(), payload_bytes);
    assert_eq!(events.iter().map(|event| event.materialized_spans).sum::<u64>(), spans);
    assert_eq!(events.iter().map(|event| event.materialized_occurrences).sum::<u64>(), occurrences);
    let decisions = replay_exact_key_reuse(&events);
    assert_eq!(decisions[0].disposition, "physical_access");
    assert_eq!(decisions[1].disposition, "exact_key_reuse");
    assert_eq!(decisions[1].reused_from_event, Some(1));
    assert_eq!(decisions[4].disposition, "physical_access"); // enumeration is never memoized as a key lookup
    let second_query = replay_exact_key_reuse(&events[1..2]);
    assert_eq!(second_query[0].disposition, "physical_access"); // reuse never crosses query boundaries
    assert!(replay_exact_key_reuse(&[]).is_empty()); // explicit zero-opportunity replay

    // Malformed stream is a failed access, never an empty successful result.
    let malformed = StreamIdx { doc_off: vec![0, 1], blk_off: vec![0, 0, 0, 0, 0], bytes: vec![0x80] };
    let (bad, bad_events) = with_access_trace(|| malformed.occ(0, 0, 2, &mut Vec::new()));
    assert_eq!(bad.unwrap_err(), gen_engine::pos_store::CodecError::Truncated);
    assert_eq!(bad_events[0].outcome, "error");
    let (suppressed, suppressed_events) = with_access_trace(|| malformed.span_count(0, 0, 2));
    assert_eq!(suppressed, 0);
    assert_eq!(suppressed_events[0].outcome, "error_suppressed");
    let (enumeration_error, enumeration_error_events) = with_access_trace(|| {
        malformed.for_each_span(0, 0, &mut Vec::new(), &mut |_, _| {}).unwrap_err()
    });
    assert_eq!(enumeration_error, gen_engine::pos_store::CodecError::Truncated);
    assert_eq!(enumeration_error_events[0].outcome, "error");
    assert_eq!(enumeration_error_events[0].block_headers_visited, 1);
    assert_eq!(enumeration_error_events[0].header_bytes_inspected, 1);

    // Nested callback access keeps parent identity explicit and counters reconcile inclusively.
    gen_engine::pos_store::counters::reset();
    let (_, nested_events) = with_access_trace(|| {
        let mut enumeration_scratch = Vec::new();
        let mut lookup_scratch = Vec::new();
        stream.for_each_span(0, 0, &mut enumeration_scratch, &mut |term, _| {
            if term == 5 { assert_eq!(stream.occ(0, 0, 2, &mut lookup_scratch).unwrap().len(), 1); }
        }).unwrap();
    });
    assert_eq!(nested_events.len(), 2);
    assert_eq!(nested_events[0].parent_event, None);
    assert_eq!(nested_events[1].parent_event, Some(nested_events[0].event_sequence));
    assert_eq!(nested_events[0].operation, "for_each_span");
    assert_eq!(nested_events[1].operation, "occ");
    let [nested_spans, nested_occurrences, nested_bytes, nested_steps] = gen_engine::pos_store::counters::snapshot();
    assert_eq!(nested_events.iter().map(|event| event.headers_visited).sum::<u64>(), nested_steps);
    assert_eq!(nested_events.iter().map(|event| event.payload_bytes_handed_to_decoder).sum::<u64>(), nested_bytes);
    assert_eq!(nested_events.iter().map(|event| event.materialized_spans).sum::<u64>(), nested_spans);
    assert_eq!(nested_events.iter().map(|event| event.materialized_occurrences).sum::<u64>(), nested_occurrences);
    assert!(nested_events[0].temporary_span_descriptor_capacity_bytes > 0);
    assert!(nested_events[1].temporary_position_buffer_capacity_bytes >= std::mem::size_of::<DensePos>() as u64);

    // Identity checks are exact across namespace, document, revision, length and digest.
    let identity = PinnedSourceIdentity { namespace: "longprose".into(), document_id: 7, revision_id: 2, byte_len: 11, content_blake3: [7; 32] };
    assert_eq!(verify_source_identity(&identity, &identity), Ok(()));
    let mut wrong = identity.clone(); wrong.namespace = "scale_100k".into();
    assert_eq!(verify_source_identity(&identity, &wrong), Err("namespace_mismatch"));
    wrong = identity.clone(); wrong.document_id += 1;
    assert_eq!(verify_source_identity(&identity, &wrong), Err("document_id_mismatch"));
    wrong = identity.clone(); wrong.revision_id += 1;
    assert_eq!(verify_source_identity(&identity, &wrong), Err("revision_mismatch"));
    wrong = identity.clone(); wrong.byte_len += 1;
    assert_eq!(verify_source_identity(&identity, &wrong), Err("byte_length_mismatch"));
    wrong = identity.clone(); wrong.content_blake3[0] ^= 1;
    assert_eq!(verify_source_identity(&identity, &wrong), Err("content_digest_mismatch"));

    // Controlled allocator lifecycle: live requested bytes return exactly to baseline after realloc/free.
    let before = LIVE_BYTES.load(Ordering::Relaxed);
    PEAK_BYTES.store(before, Ordering::Relaxed);
    let alloc_before = ALLOC_CALLS.load(Ordering::Relaxed);
    let realloc_before = REALLOC_CALLS.load(Ordering::Relaxed);
    let dealloc_before = DEALLOC_CALLS.load(Ordering::Relaxed);
    unsafe {
        let l16 = Layout::from_size_align(16, 8).unwrap();
        let l32 = Layout::from_size_align(32, 8).unwrap();
        let p = GLOBAL.alloc(l16);
        assert!(!p.is_null());
        assert_eq!(LIVE_BYTES.load(Ordering::Relaxed), before + 16);
        let q = GLOBAL.realloc(p, l16, 32);
        assert!(!q.is_null());
        assert_eq!(LIVE_BYTES.load(Ordering::Relaxed), before + 32);
        GLOBAL.dealloc(q, l32);
    }
    assert_eq!(LIVE_BYTES.load(Ordering::Relaxed), before);
    assert!(PEAK_BYTES.load(Ordering::Relaxed) >= before + 32);
    assert_eq!(ALLOC_CALLS.load(Ordering::Relaxed) - alloc_before, 1);
    assert_eq!(REALLOC_CALLS.load(Ordering::Relaxed) - realloc_before, 1);
    assert_eq!(DEALLOC_CALLS.load(Ordering::Relaxed) - dealloc_before, 1);

    // Typed unsupported-domain refusals retain the exact rejected value and never encode it.
    let bad_field = [DensePos { field: 2, pos: 0, seg: 0 }];
    let mut encoded = Vec::new();
    assert_eq!(gen_engine::pos_store::encode_span(&bad_field, &mut encoded), Err(gen_engine::pos_store::CodecError::FieldOutOfDomain(2)));
    assert_eq!(gen_engine::pos_store::checked_u32(u64::from(u32::MAX) + 1), Err(gen_engine::pos_store::CodecError::OffsetOverflow(u64::from(u32::MAX) + 1)));

    // Versioned durable output: independently decode every JSONL row, compare all fields and detect truncation.
    let temp = tempfile::tempdir().unwrap();
    let path = temp.path().join("events.jsonl");
    let expected_records = events.iter().map(|event| event.persistent_v1()).collect::<Vec<_>>();
    {
        use std::io::Write;
        let mut file = std::fs::File::create(&path).unwrap();
        for record in &expected_records { serde_json::to_writer(&mut file, record).unwrap(); file.write_all(b"\n").unwrap(); }
        file.flush().unwrap();
        file.sync_all().unwrap();
    }
    let bytes = std::fs::read(&path).unwrap();
    let digest = blake3::hash(&bytes);
    let line_count = bytes.iter().filter(|&&byte| byte == b'\n').count();
    assert_eq!(line_count, events.len());
    let readback = std::fs::read(&path).unwrap();
    assert_eq!(blake3::hash(&readback), digest);
    let readback_records = readback.split(|&byte| byte == b'\n').filter(|line| !line.is_empty())
        .map(|line| serde_json::from_slice::<AccessEventRecordV1>(line).unwrap()).collect::<Vec<_>>();
    assert_eq!(readback_records, expected_records);
    assert!(readback_records.iter().all(|record| record.schema == "genesis.ig01m.access-event/v1"));
    std::fs::OpenOptions::new().write(true).open(&path).unwrap().set_len(bytes.len() as u64 - 8).unwrap();
    let truncated = std::fs::read(&path).unwrap();
    assert_ne!(blake3::hash(&truncated), digest);
    assert_ne!(truncated.len(), bytes.len());
    let final_line = truncated.split(|&byte| byte == b'\n').filter(|line| !line.is_empty()).last().unwrap();
    assert!(serde_json::from_slice::<AccessEventRecordV1>(final_line).is_err());
}
