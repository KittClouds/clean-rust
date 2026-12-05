use gen_engine::{
    direct_runtime::DensePos,
    entropy_math::EntropyArm,
    pack_eval::PassageRecord,
    pos_store::{self, NestedIdx, NestedNs, PosLayout, SpanIdx, StreamIdx, NS_COUNT},
    GenEngine, V3Config,
};

fn fixture() -> NestedIdx {
    let mut ns: [NestedNs; NS_COUNT] = std::array::from_fn(|_| NestedNs::default());
    for (i, value) in ns.iter_mut().enumerate() {
        value.dir.push(vec![(100 + i as u32, 0, 2)]);
        value.pool.extend([
            DensePos {
                field: 0,
                pos: 3 + i as u32,
                seg: 1,
            },
            DensePos {
                field: 1,
                pos: 9 + i as u32,
                seg: 2,
            },
        ]);
    }
    NestedIdx { ns }
}

fn tiny_passage() -> [PassageRecord; 1] {
    [PassageRecord {
        id: 1,
        title: String::new(),
        text: "alpha beta alpha".into(),
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    }]
}

#[test]
fn clean_span_and_document_stream_round_trip() {
    let reference = fixture();
    let p1 = SpanIdx::from_nested(&reference).unwrap();
    let p2 = StreamIdx::from_nested(&reference).unwrap();
    assert_eq!(pos_store::round_trip(&reference, &p1), (5, 10, 0, 0));
    assert_eq!(pos_store::round_trip(&reference, &p2), (5, 10, 0, 0));
}

#[test]
fn malformed_restart_and_truncated_stream_are_typed_errors() {
    let mut stream = StreamIdx::from_nested(&fixture()).unwrap();
    let mut scratch = Vec::new();
    stream.blk_off[0] = u32::MAX;
    assert!(stream
        .for_each_span(0, 0, &mut scratch, &mut |_, _| {})
        .is_err());

    let mut stream = StreamIdx::from_nested(&fixture()).unwrap();
    stream.bytes.pop();
    assert!(stream
        .for_each_span(4, 0, &mut scratch, &mut |_, _| {})
        .is_err());
}

#[test]
fn empty_absent_zero_count_corrupt_and_unsupported_remain_distinct() {
    let mut empty: [NestedNs; NS_COUNT] = std::array::from_fn(|_| NestedNs::default());
    for namespace in &mut empty {
        namespace.dir.push(Vec::new());
    }
    let empty = StreamIdx::from_nested(&NestedIdx { ns: empty }).unwrap();
    let mut scratch = Vec::new();
    let mut visited = 0;
    empty
        .for_each_span(0, 0, &mut scratch, &mut |_, _| visited += 1)
        .unwrap();
    assert_eq!(visited, 0);
    assert_eq!(empty.span_count(0, 0, 99), 0); // unknown term in valid empty block
    assert!(empty.occ(99, 0, 99, &mut scratch).is_err()); // unsupported namespace

    let mut zero: [NestedNs; NS_COUNT] = std::array::from_fn(|_| NestedNs::default());
    zero[0].dir.push(vec![(7, 0, 0)]);
    let zero = StreamIdx::from_nested(&NestedIdx { ns: zero }).unwrap();
    let mut zero_tid = None;
    zero.for_each_span(0, 0, &mut scratch, &mut |tid, positions| {
        assert!(positions.is_empty());
        zero_tid = Some(tid);
    })
    .unwrap();
    assert_eq!(zero_tid, Some(7)); // valid zero-occurrence span is present
    assert_eq!(zero.span_count(0, 0, 7), 0);

    let mut damaged = StreamIdx::from_nested(&fixture()).unwrap();
    damaged.bytes.truncate(1);
    assert_eq!(damaged.span_count(0, 0, 100), 0); // frozen API collapses walk failure
    assert!(damaged
        .for_each_span(0, 0, &mut scratch, &mut |_, _| {})
        .is_err());
}

#[test]
fn all_five_entropy_configs_preserve_layout_specific_boundary() {
    let arms = [
        EntropyArm::PciCoverage,
        EntropyArm::PciLexical,
        EntropyArm::AddUnit,
        EntropyArm::AddMean { mu: 0.25 },
        EntropyArm::ResoEntropy,
    ];
    for (index, arm) in arms.into_iter().enumerate() {
        let config = V3Config::entropy_arm("phase-a-domain-control", arm);
        let result = GenEngine::build_v3(&tiny_passage(), true, config);
        if cfg!(any(
            feature = "layout-p0",
            feature = "layout-p1",
            feature = "layout-p2"
        )) {
            match result {
                Err(error) => assert!(
                    error.contains("EntropyArmUnsupported"),
                    "arm {index} returned wrong refusal: {error}"
                ),
                Ok(_) => panic!("compressed layout silently accepted entropy arm {index}"),
            }
        } else {
            assert!(
                result.is_ok(),
                "R0 distinction unexpectedly refused arm {index}"
            );
        }
    }
}
