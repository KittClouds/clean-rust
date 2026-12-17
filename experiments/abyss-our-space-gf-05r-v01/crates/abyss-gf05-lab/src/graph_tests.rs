use super::*;

#[test]
fn zero_cycle_and_diamond_deletion_match_full_reconstruction() {
    let g = Graph::new(
        5,
        &[
            Edge { u: 0, v: 1, w: 0 },
            Edge { u: 1, v: 0, w: 0 },
            Edge { u: 1, v: 2, w: 1 },
            Edge { u: 0, v: 2, w: 1 },
            Edge { u: 2, v: 3, w: 1 },
            Edge { u: 1, v: 3, w: 2 },
        ],
    )
    .unwrap();
    let mutation = Mutation {
        step: 0,
        kind: "delete".into(),
        u: 2,
        v: 3,
        before: Some(1),
        after: None,
        complete: true,
    };
    let next = g.apply(&mutation).unwrap();
    let old = g.all_distances();
    let repair = g.deletion_increase_repair(&next, &old, 2, 3, 1);
    assert_eq!(repair.selective, next.all_distances());
    assert_eq!(repair.tight_rows, 3);
    assert_eq!(g.witness(0, 3).unwrap().last(), Some(&3));
}

#[test]
fn insertion_formula_matches_full_reach_and_checked_dijkstra() {
    let g = Graph::new(4, &[Edge { u: 0, v: 1, w: 4 }, Edge { u: 2, v: 3, w: 2 }]).unwrap();
    let changed = Graph::new(
        4,
        &[
            Edge { u: 0, v: 1, w: 4 },
            Edge { u: 2, v: 3, w: 2 },
            Edge { u: 1, v: 2, w: 0 },
        ],
    )
    .unwrap();
    let old_reach = g.all_reachability();
    let old_distances = g.all_distances();
    let (reach, _) = g.insert_reachability_formula(&old_reach, 1, 2);
    assert_eq!(reach, changed.all_reachability());
    assert_eq!(
        g.insert_distance_formula(&old_distances, 1, 2, 0),
        changed.all_distances()
    );
}

#[test]
fn unchanged_distance_does_not_preserve_a_deleted_witness() {
    let control = witness_transition_control().unwrap();
    assert_eq!(control.old_distance, Some(2));
    assert_eq!(control.new_distance, Some(2));
    assert_eq!(control.old_witness, Some(vec![0, 1, 3]));
    assert!(!control.old_witness_valid_after_edit);
    assert_eq!(control.reconstructed_witness, Some(vec![0, 2, 3]));
    assert!(control.reconstructed_witness_valid);
}

#[test]
fn mutation_receipts_fail_closed_on_incomplete_or_mistyped_edits() {
    let graph = Graph::new(2, &[Edge { u: 0, v: 1, w: 3 }]).unwrap();
    for mutation in [
        Mutation {
            step: 0,
            kind: "delete".into(),
            u: 0,
            v: 1,
            before: Some(3),
            after: None,
            complete: false,
        },
        Mutation {
            step: 0,
            kind: "decrease".into(),
            u: 0,
            v: 1,
            before: Some(3),
            after: Some(4),
            complete: true,
        },
        Mutation {
            step: 0,
            kind: "insert".into(),
            u: 0,
            v: 1,
            before: Some(3),
            after: Some(4),
            complete: true,
        },
    ] {
        assert!(graph.apply(&mutation).is_err());
    }
}

#[test]
fn malformed_and_multiline_fixture_loads_refuse() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("bad.json");
    fs::write(&path, b"{\"schema\":\"broken\"}").unwrap();
    assert!(read_fixture(&path).is_err());
    fs::write(&path, b"{}\n{}\n").unwrap();
    assert!(read_fixture(&path).is_err());
}

#[test]
fn dense_reference_population_and_duplicate_edges_are_guarded() {
    assert!(matches!(
        Graph::new(MAX_ALL_PAIRS_GRAPH_NODES + 1, &[]),
        Err(Error::Limit(_))
    ));
    assert!(matches!(
        Graph::new(2, &[Edge { u: 0, v: 1, w: 1 }, Edge { u: 0, v: 1, w: 2 }]),
        Err(Error::InvalidFixture(_))
    ));
}
