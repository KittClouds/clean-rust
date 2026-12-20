#![cfg(all(feature = "ig01m_instrumentation", feature = "idx_p2", feature = "idx_counters"))]

use std::alloc::{GlobalAlloc, Layout, System};
use std::sync::atomic::{AtomicI64, Ordering};

use gen_engine::ig01m_instrumentation::{
    replay_exact_key_reuse, verify_source_identity, with_access_trace, PinnedSourceIdentity,
};
use gen_engine::pos_store::{DensePos, NestedIdx, NestedNs, PosLayout, StreamIdx, NS_COUNT};

struct TestAllocator;
static LIVE_BYTES: AtomicI64 = AtomicI64::new(0);
static PEAK_BYTES: AtomicI64 = AtomicI64::new(0);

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
        if !ptr.is_null() { let now = LIVE_BYTES.fetch_add(layout.size() as i64, Ordering::Relaxed) + layout.size() as i64; raise_peak(now); }
        ptr
    }
    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        let ptr = System.alloc_zeroed(layout);
        if !ptr.is_null() { let now = LIVE_BYTES.fetch_add(layout.size() as i64, Ordering::Relaxed) + layout.size() as i64; raise_peak(now); }
        ptr
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        let out = System.realloc(ptr, layout, new_size);
        if !out.is_null() { let now = LIVE_BYTES.fetch_add(new_size as i64 - layout.size() as i64, Ordering::Relaxed) + new_size as i64 - layout.size() as i64; raise_peak(now); }
        out
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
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
        let mut keys = Vec::new();
        stream.for_each_span(0, 0, &mut scratch, &mut |key, _| keys.push(key)).unwrap();
        assert_eq!(keys, vec![2, 5, 9]);
        assert_eq!(stream.span_count(0, 0, 9), 0);
        assert_eq!(stream.occ(99, 0, 1, &mut scratch), Err(gen_engine::pos_store::CodecError::NamespaceMissing));
    });
    let _ = result;
    let [spans, occurrences, payload_bytes, headers] = gen_engine::pos_store::counters::snapshot();
    assert_eq!((spans, occurrences, payload_bytes, headers), (5, 7, 19, 13));
    assert_eq!(events.len(), 6);
    assert_eq!(events.iter().map(|event| event.term_key).collect::<Vec<_>>(), vec![Some(5), Some(5), Some(8), None, Some(9), Some(1)]);
    assert_eq!(events.iter().map(|event| event.outcome).collect::<Vec<_>>(), vec!["hit", "hit", "miss", "complete", "hit_empty", "unsupported"]);
    assert_eq!(events.iter().map(|event| event.headers_visited).sum::<u64>(), headers);
    assert_eq!(events.iter().map(|event| event.payload_bytes_handed_to_decoder).sum::<u64>(), payload_bytes);
    assert_eq!(events.iter().map(|event| event.materialized_spans).sum::<u64>(), spans);
    assert_eq!(events.iter().map(|event| event.materialized_occurrences).sum::<u64>(), occurrences);
    let decisions = replay_exact_key_reuse(&events);
    assert_eq!(decisions[0].disposition, "physical_access");
    assert_eq!(decisions[1].disposition, "exact_key_reuse");
    assert_eq!(decisions[1].reused_from_event, Some(1));
    assert_eq!(decisions[3].disposition, "physical_access"); // enumeration is never memoized as a key lookup

    // Malformed stream is a failed access, never an empty successful result.
    let malformed = StreamIdx { doc_off: vec![0, 1], blk_off: vec![0, 0, 0, 0, 0], bytes: vec![0x80] };
    let (bad, bad_events) = with_access_trace(|| malformed.occ(0, 0, 2, &mut Vec::new()));
    assert_eq!(bad.unwrap_err(), gen_engine::pos_store::CodecError::Truncated);
    assert_eq!(bad_events[0].outcome, "error");

    // Identity checks are exact across namespace, document, revision, length and digest.
    let identity = PinnedSourceIdentity { namespace: "longprose".into(), document_id: 7, revision_id: 2, byte_len: 11, content_blake3: [7; 32] };
    assert_eq!(verify_source_identity(&identity, &identity), Ok(()));
    let mut wrong = identity.clone(); wrong.document_id += 1;
    assert_eq!(verify_source_identity(&identity, &wrong), Err("document_id_mismatch"));
    wrong = identity.clone(); wrong.content_blake3[0] ^= 1;
    assert_eq!(verify_source_identity(&identity, &wrong), Err("content_digest_mismatch"));

    // Controlled allocator lifecycle: live requested bytes return exactly to baseline after realloc/free.
    let before = LIVE_BYTES.load(Ordering::Relaxed);
    PEAK_BYTES.store(before, Ordering::Relaxed);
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

    // Durable output: complete JSONL readback is bound by byte length and digest; truncation is detected.
    let temp = tempfile::tempdir().unwrap();
    let path = temp.path().join("events.jsonl");
    {
        use std::io::Write;
        let mut file = std::fs::File::create(&path).unwrap();
        for event in &events { serde_json::to_writer(&mut file, event).unwrap(); file.write_all(b"\n").unwrap(); }
        file.flush().unwrap();
        file.sync_all().unwrap();
    }
    let bytes = std::fs::read(&path).unwrap();
    let digest = blake3::hash(&bytes);
    let line_count = bytes.iter().filter(|&&byte| byte == b'\n').count();
    assert_eq!(line_count, events.len());
    assert_eq!(blake3::hash(&std::fs::read(&path).unwrap()), digest);
    std::fs::OpenOptions::new().write(true).open(&path).unwrap().set_len(bytes.len() as u64 - 1).unwrap();
    let truncated = std::fs::read(&path).unwrap();
    assert_ne!(blake3::hash(&truncated), digest);
    assert_ne!(truncated.len(), bytes.len());
}
