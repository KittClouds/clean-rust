use genesis_graph::{GraphAutomaton, GraphEdge};
use genesis_types::{AutomatonState, EdgeId, NodeId, RelationType};
use memory_ascent_bc1::RelationKind;
use memory_ascent_graph::{
    edge_id_of, exercise, relation_type_of, LineageAutomaton, MA_CONTRADICTS_TAG, MA_SUPPORTS_TAG,
};
use serde_json::Value;

fn edge(relation: RelationType) -> GraphEdge {
    GraphEdge {
        from: NodeId(1),
        to: NodeId(2),
        edge_id: EdgeId(7),
        relation,
    }
}

fn ratio(value: &Value) -> f64 {
    value.as_f64().expect("ratio is a number")
}

fn count(value: &Value) -> u64 {
    value.as_u64().expect("count is an integer")
}

#[test]
fn lineage_automaton_accepts_only_typed_lineage_edges() {
    let lineage = LineageAutomaton { allow_identity: false };
    let identity = LineageAutomaton { allow_identity: true };
    let state = AutomatonState(0);
    assert_eq!(lineage.transition(state, edge(RelationType::DependsOn)), Some(state));
    assert_eq!(lineage.transition(state, edge(RelationType::Supersedes)), Some(state));
    assert_eq!(lineage.transition(state, edge(RelationType::SameEntity)), None);
    assert_eq!(identity.transition(state, edge(RelationType::SameEntity)), Some(state));
    // Unknown tags are never coerced into a lineage edge.
    assert_eq!(lineage.transition(state, edge(RelationType::Unknown(MA_SUPPORTS_TAG))), None);
    assert_eq!(identity.transition(state, edge(RelationType::Unknown(MA_CONTRADICTS_TAG))), None);
}

#[test]
fn memory_ascent_relation_kinds_map_without_coercion() {
    assert_eq!(relation_type_of(RelationKind::DependsOn), RelationType::DependsOn);
    assert_eq!(relation_type_of(RelationKind::Supersedes), RelationType::Supersedes);
    assert_eq!(relation_type_of(RelationKind::Supports), RelationType::Unknown(MA_SUPPORTS_TAG));
    assert_eq!(relation_type_of(RelationKind::Contradicts), RelationType::Unknown(MA_CONTRADICTS_TAG));
}

#[test]
fn edge_identity_is_a_pure_function_of_the_relation_id() {
    assert_eq!(edge_id_of("rel:t00:a-depends-b"), edge_id_of("rel:t00:a-depends-b"));
    assert_ne!(edge_id_of("rel:t00:a-depends-b"), edge_id_of("rel:t00:b-depends-c"));
}

#[test]
fn cross_organ_exercise_meets_its_acceptance_checks() {
    let scratch = tempfile::tempdir().expect("scratch dir");
    let receipt = exercise::run(&scratch.path().join("work")).expect("exercise runs");

    // G1-G2: the substrate pins every fixture revision and every relation.
    let substrate = &receipt["g1_g2_substrate"];
    assert_eq!(count(&substrate["pinned_revisions"]), 60);
    assert_eq!(count(&substrate["relations"]), 36);
    assert_eq!(substrate["ordinal_roundtrip_ok"], true);
    assert_eq!(count(&substrate["identity_candidates"]["registered"]), 6);
    assert_eq!(count(&substrate["identity_candidates"]["proposed"]), 6);

    // G4: lexical seeds are exactly the query-bearing revision of each topic.
    let arms = &receipt["g3_g4_arms"];
    assert_eq!(arms["lexical_seeds_are_only_the_a_revision"], true);
    assert_eq!(count(&arms["lexical_seed_hits_total"]), 12);

    // G3: lineage traversal acquires the two-hop chain that lexical retrieval cannot reach.
    let lexical = &arms["lexical_only"];
    let lineage = &arms["lexical_plus_lineage"];
    let identity = &arms["lexical_plus_lineage_plus_registered_identity"];
    assert_eq!(count(&lexical["truth_recall"]["hits"]), 12);
    assert_eq!(count(&lineage["truth_recall"]["hits"]), 36);
    assert_eq!(count(&identity["truth_recall"]["hits"]), 42);
    assert_eq!(count(&lineage["acquired_outside_lexical_truth"]), 24);
    assert_eq!(ratio(&arms["recall_summary"]["lexical"]), 0.25);
    assert_eq!(ratio(&arms["recall_summary"]["lineage"]), 0.75);
    assert_eq!(ratio(&arms["recall_summary"]["lineage_plus_identity"]), 0.875);

    // G3 typed rejection and isolation: the decoy and other topics never leak in.
    for arm in [lexical, lineage, identity] {
        assert_eq!(count(&arm["decoy_reached"]), 0);
        assert_eq!(count(&arm["cross_topic_leaks"]), 0);
    }

    // G4 identity gate: registered candidates are reachable, proposed ones never are.
    assert_eq!(count(&identity["identity_alias_reached_registered_topics"]), 6);
    assert_eq!(count(&identity["identity_alias_reached_proposed_topics"]), 0);
    assert_eq!(count(&lineage["identity_alias_reached_registered_topics"]), 0);

    // G4 resolution: every acquired revision resolves to its evidence line.
    assert_eq!(count(&lineage["acquired_evidence_resolved"]), 24);
    assert_eq!(count(&identity["acquired_evidence_resolved"]), 30);
    assert_eq!(count(&lineage["acquired_evidence_resolution_failures"]), 0);
    assert_eq!(count(&identity["acquired_evidence_resolution_failures"]), 0);

    // G5 permissions: a denied target truncates, a denied source fails, the gate blocks reads.
    let lifecycle = &receipt["g5_lifecycle_and_permissions"];
    assert_eq!(
        lifecycle["denied_target_c0"]["traversal"]["status"],
        "Incomplete(ProviderTruncated)"
    );
    let target_visits = lifecycle["denied_target_c0"]["traversal"]["visited"]
        .as_array()
        .expect("visited list");
    assert!(target_visits
        .iter()
        .all(|visit| visit["ref"] != "t00-c@t00-c-r1"));
    assert_eq!(
        lifecycle["denied_source_a0"]["traversal"]["error"],
        "Provider(AccessDenied)"
    );
    assert_eq!(lifecycle["denied_c0_resolution"], "Err(\"PermissionDenied\")");

    // G5 revision lifecycle: supersession changes the pinned environment, keeps the old
    // revision readable and unchanged, and is not reached from the old pointer.
    assert_eq!(lifecycle["pre_result_flagged_stale_after_supersede"], true);
    assert_eq!(lifecycle["old_revision_payload_unchanged"], true);
    assert_eq!(lifecycle["resource_head_after_supersede"], "t00-b-r2");
    assert_eq!(lifecycle["superseding_revision_reached_from_old_pointer"], false);

    // G5 restoration: reopening the pre-change backup reproduces the same pin and results.
    assert_eq!(lifecycle["restore_from_backup"]["restored_matches_pre"], true);
    assert_eq!(
        lifecycle["restore_from_backup"]["restored_topology"],
        lifecycle["pre_environment"]["topology"]
    );
}
