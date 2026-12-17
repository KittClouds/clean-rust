use abyss_living_eye_01_corrected::le01_contract::{
    checked_dot_i128, cmp_exact_real_dots, exact_real_dot_f32, AccessTier, ArithmeticMode,
    AuthorityScope, ChangeReceipt, GraphEdge, NodeMeta, OutputObligations, ReceiptOp,
    TaskContract,
};
use abyss_living_eye_01_corrected::le02_memory_of_distinction::{
    run_le02_suite, AcquisitionStats, AnchorMode, CoupledIntObserver, IntNumericalAnchor,
    IntSourceProvider, StructuralStatus,
};
use abyss_living_eye_01_corrected::le03_closed_eye::{
    run_le03_suite, LivingEyeIntState, TransitionKind,
};
use abyss_living_eye_01_corrected::le04_creative_eye::run_le04_suite;
use abyss_living_eye_01_corrected::le05_inhabited_eye::run_le05_suite;

#[test]
fn h1_creative_eye_continuation_and_obstruction() {
    let s = run_le04_suite();
    assert_eq!(s.bell_6_partition_count, 203);
    assert!(s.nontransitive_control_passed);
    assert!(s.depth2_delayed_divergence_control_passed);
    assert!(s.deterministic_transform_rejected);
    assert!(s.transparent_macro_control_passed);
    assert!(s.eye_structural_conflict_resolved);
    assert!(s.unrecoverable_obstruction_preserved);
    assert_eq!(s.full_successor_d4_suffices_count, s.num_random_systems);
    assert!(s.opaque_d4_present_suffices_count < s.num_random_systems);
    assert!(s.opaque_extra_conflicts_after_d1 > 0);
}

#[test]
fn h2_h3_h4_memory_of_distinction_and_controls() {
    let s = run_le02_suite().unwrap();
    assert!(s.pass2_numerical_checks >= 1000);
    assert_eq!(s.pass2_numerical_mismatches, 0);
    assert!(s.pass2_broken_control_violations > 0);
    assert!(s.pass2_structural_checks >= 1000);
    assert_eq!(s.pass2_structural_mismatches, 0);
    assert!(s.pass2_structural_repairs_answer_changed > 0);
    assert!(s.pass2_structural_repairs_answer_remained_true > 0);
    assert!(s.pass3_coupled_tasks >= 1000);
    assert_eq!(s.pass3_ordered_mismatches, 0);
    assert!(s.pass3_underfilled_tasks > 0);
    assert!(s.high_score_entrant_control_passed);
    assert!(s.low_score_entrant_control_passed);
    assert!(s.underfilled_control_passed);
}

#[test]
fn h5_closed_eye_reload_atomicity_and_counterexamples() {
    let s = run_le03_suite().unwrap();
    assert_eq!(s.reload_oracle_mismatches, 0);
    assert!(s.retain_transitions >= 2);
    assert!(s.repair_transitions >= 2);
    assert!(s.unknown_transitions >= 1);
    assert!(s.refuse_transitions >= 1);
    assert!(s.failed_validation_atomic_preserved);
    assert!(s.answer_only_cache_counterexample_caught);
    assert!(s.dropped_excluded_anchor_counterexample_caught);
    assert!(s.authority_revocation_refused);
}

#[test]
fn h7_inhabited_wild_body_scoped_transfer() {
    let s = run_le05_suite().unwrap();
    assert_eq!(s.rows, 865);
    assert_eq!(s.dim, 768);
    assert_eq!(s.edges_count, 552);
    assert_eq!(s.parity_mismatches, 0);
    assert!(s.reload_succeeded);
    assert!(s.invalid_receipt_refused_atomically);
    assert!(s.underfilled_root_verified);
    assert!(s.retain_count >= 1);
    assert!(s.repair_count >= 1);
}

#[test]
fn le01_catastrophic_cancellation_and_authority_guard() {
    let q = [1.0f32, 1.0f32];
    let a = [1e6f32, 1.0f32];
    let b = [1e6f32, 0.0f32];
    let da = exact_real_dot_f32(&q, &a).unwrap();
    let db = exact_real_dot_f32(&q, &b).unwrap();
    assert!(da > db);
    assert_eq!(
        cmp_exact_real_dots(&q, &a, &b).unwrap(),
        std::cmp::Ordering::Greater
    );

    let nodes = vec![
        NodeMeta { id: "root".into(), domain: "notebook".into(), tier: AccessTier::DomainShared },
        NodeMeta { id: "secret".into(), domain: "private".into(), tier: AccessTier::Private },
    ];
    let auth = AuthorityScope::from_universe(&nodes, vec!["notebook".into()], vec![AccessTier::DomainShared]);
    let task = TaskContract {
        root: 0,
        k: 2,
        arithmetic: ArithmeticMode::ExactInteger,
        obligations: OutputObligations::default(),
        relation_filter: None,
    };
    let mut state = LivingEyeIntState::new(nodes.clone(), auth.clone(), task.clone(), AnchorMode::Directional, vec![1]);
    let edges = vec![GraphEdge { from: 0, to: 1, kind: "link".into() }];
    let vecs = vec![vec![1], vec![999]];
    let mut prov = IntSourceProvider {
        nodes: &nodes,
        edges: &edges,
        vectors: &vecs,
        query: &[1],
        auth: &auth,
        relation_filter: None,
        gen: 0,
        stats: AcquisitionStats::default(),
    };
    let res = state.observe(Some(&mut prov));
    assert_eq!(res.kind, TransitionKind::Repair);
    assert_eq!(res.delivered.unwrap().ordered_ids, vec!["root"]);
    // Incomplete deletion receipt invalidates Established witness
    let mut st = StructuralStatus::Established { path: edges.clone() };
    st.apply_graph_delete(&[], false, &auth, &nodes, 0, None);
    assert!(matches!(st, StructuralStatus::Unresolved));
    // Reorder / mixed-gen receipt fails atomically
    let before = state.to_json_bytes().unwrap();
    let bad = ChangeReceipt {
        from_gen: 99,
        to_gen: 100,
        universe_hash: auth.universe_hash.clone(),
        authority_hash: auth.digest(),
        op: ReceiptOp::QueryChange,
    };
    assert!(state.apply_receipt_atomic(&bad, &[1]).is_err());
    assert_eq!(state.to_json_bytes().unwrap(), before);
    let _ = (checked_dot_i128(&[1], &[2]).unwrap(), IntNumericalAnchor::from_exact(&[1], &[1], 0).unwrap(), CoupledIntObserver::new(nodes, auth, 0, AnchorMode::Rolling, vec![1], 0, None));
}
