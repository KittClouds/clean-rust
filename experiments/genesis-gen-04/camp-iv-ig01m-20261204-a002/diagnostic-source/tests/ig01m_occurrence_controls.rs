#![cfg(feature = "ig01m_instrumentation")]

use gen_engine::direct_runtime::DensePos;
use gen_engine::pos_store::{FlatIdx, NestedIdx, NestedNs, PosLayout, SpanIdx, StreamIdx, NS_COUNT};

fn fixture() -> NestedIdx {
    let mut ns: [NestedNs; NS_COUNT] = std::array::from_fn(|_| NestedNs::default());
    ns[0].dir = vec![vec![(2, 0, 1), (5, 1, 2), (9, 3, 0)]];
    ns[0].pool = vec![
        DensePos { field: 0, pos: 3, seg: 1 },
        DensePos { field: 1, pos: 4, seg: 1 },
        DensePos { field: 1, pos: 4, seg: 1 },
    ];
    NestedIdx { ns }
}

#[test]
fn ig01m_ordered_occurrences_match_across_r0_p0_p1_p2() {
    let nested = fixture();
    let flat = FlatIdx::from_nested(nested.clone()).unwrap();
    let span = SpanIdx::from_nested(&nested).unwrap();
    let stream = StreamIdx::from_nested(&nested).unwrap();
    let layouts: [(&dyn PosLayout, &str); 4] = [
        (&nested, "R0"),
        (&flat, "P0"),
        (&span, "P1"),
        (&stream, "P2"),
    ];
    let expected = vec![
        (2_u32, vec![DensePos { field: 0, pos: 3, seg: 1 }]),
        (5_u32, vec![
            DensePos { field: 1, pos: 4, seg: 1 },
            DensePos { field: 1, pos: 4, seg: 1 },
        ]),
        (9_u32, Vec::new()),
    ];

    for (layout, name) in layouts {
        let mut scratch = Vec::new();
        let values = layout.occ(0, 0, 5, &mut scratch).unwrap();
        assert_eq!(values, expected[1].1.as_slice(), "occurrence mismatch in {name}");
        assert_eq!(layout.span_count(0, 0, 5), 2, "count mismatch in {name}");
        assert_eq!(layout.span_count(0, 0, 9), 0, "empty span count mismatch in {name}");

        let mut observed = Vec::new();
        layout.for_each_span(0, 0, &mut scratch, &mut |term, occurrences| {
            observed.push((term, occurrences.to_vec()));
        }).unwrap();
        assert_eq!(observed, expected, "enumeration order/multiplicity mismatch in {name}");
    }
}
