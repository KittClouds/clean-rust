use gen_engine::{
    direct_runtime::DensePos,
    pos_store::{self, NestedIdx, NestedNs, NS_COUNT},
};

fn fixture() -> NestedIdx {
    let mut ns: [NestedNs; NS_COUNT] = std::array::from_fn(|_| NestedNs::default());
    for (i, n) in ns.iter_mut().enumerate() {
        n.dir.push(vec![(100 + i as u32, 0, 3)]);
        n.pool.extend([
            DensePos {
                field: 0,
                pos: 2 + i as u32,
                seg: 0,
            },
            DensePos {
                field: 1,
                pos: 7 + i as u32,
                seg: 2,
            },
            DensePos {
                field: 0,
                pos: 11 + i as u32,
                seg: 5,
            },
        ]);
    }
    NestedIdx { ns }
}

#[test]
fn selected_layout_preserves_synthetic_logical_spans_or_detects_injected_defect() {
    let reference = fixture();
    let selected = pos_store::select_layout(reference.clone()).expect("valid synthetic spans");
    let (spans, occurrences, mismatches, errors) = pos_store::round_trip(&reference, &selected);
    assert_eq!(spans, (NS_COUNT * 3) as u64 / 3);
    assert_eq!(occurrences, (NS_COUNT * 3) as u64);
    let injected = cfg!(any(
        feature = "defect-field",
        feature = "defect-delta",
        feature = "defect-segment",
        feature = "defect-drop",
        feature = "defect-duplicate",
        feature = "defect-offset",
        feature = "defect-namespace"
    ));
    if injected {
        assert!(mismatches + errors > 0, "injected defect did not trigger: spans={spans} occurrences={occurrences} mismatches={mismatches} errors={errors}");
    } else {
        assert_eq!((mismatches, errors), (0, 0));
    }
}
