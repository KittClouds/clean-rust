pub mod adapters;
pub mod composition;
pub mod contract;
pub mod decomposition;
pub mod temporal_opposition;

#[cfg(test)]
mod tests {
    use crate::contract::{compute_merkle_root, PublicationClass};
    use crate::temporal_opposition::{
        build_hard_negative_control_suite, detect_conflicts, extract_lifecycle_assertions_from_span,
        states_mutually_incompatible, LifecycleState,
    };
    use std::collections::BTreeSet;

    #[test]
    fn test_merkle_root_is_deterministic_and_sensitive() {
        let a = vec!["leaf1".to_string(), "leaf2".to_string(), "leaf3".to_string()];
        let r1 = compute_merkle_root(&a);
        let r2 = compute_merkle_root(&a);
        assert_eq!(r1, r2);
        let b = vec!["leaf1".to_string(), "leaf2".to_string(), "leaf3_mut".to_string()];
        assert_ne!(r1, compute_merkle_root(&b));
    }

    #[test]
    fn test_lifecycle_incompatibility_symmetry() {
        assert!(states_mutually_incompatible(
            LifecycleState::NotStarted,
            LifecycleState::ExecutedOrStopped
        ));
        assert!(states_mutually_incompatible(
            LifecycleState::PlannedUpcoming,
            LifecycleState::CompletedLive
        ));
        assert!(!states_mutually_incompatible(
            LifecycleState::NotStarted,
            LifecycleState::PlannedUpcoming
        ));
        assert!(!states_mutually_incompatible(
            LifecycleState::CompletedLive,
            LifecycleState::ExecutedOrStopped
        ));
    }

    #[test]
    fn test_same_revision_conflict_detected_on_phase4_and_cg1() {
        // Phase 4 live vs stale Next in same revision
        let mut a1 = extract_lifecycle_assertions_from_span(
            "after",
            "## Phase 4 (4A-4D, then the 4E cutover)",
            "The Rust Library has served the live store since the Phase 4E cutover (2026-09-29). 4A stress PASS.",
            "h1",
        );
        a1.extend(extract_lifecycle_assertions_from_span(
            "after",
            "## Next",
            "Phase 4: the stress and soak program, then shadow-follow of the live Python store, cutover. Items carried into it:",
            "h2",
        ));
        let c1 = detect_conflicts(&a1);
        assert_eq!(c1.len(), 1);
        assert_eq!(c1[0].subject_operation_id, "phase-4");

        // C-G1 not started vs ran on owner go in same revision
        let mut a2 = extract_lifecycle_assertions_from_span(
            "after",
            "## C-G0 residual edge-pruning census (2026-09-29; ran on the program owner's go)",
            "C-G1 (contract) and later steps are not started.",
            "h3",
        );
        a2.extend(extract_lifecycle_assertions_from_span(
            "after",
            "## C-G1 score transport under shift (2026-09-29; ran on the program owner's go)",
            "ff-s15-cg1-score-transport-01: four zero-training relative transforms...",
            "h4",
        ));
        let c2 = detect_conflicts(&a2);
        assert_eq!(c2.len(), 1);
        assert_eq!(c2[0].subject_operation_id, "c-g1");
    }

    #[test]
    fn test_all_seven_hard_negative_control_classes_zero_false_contradictions() {
        let suite = build_hard_negative_control_suite();
        assert!(suite.len() >= 21);
        let mut classes = BTreeSet::new();
        for tc in &suite {
            classes.insert(tc.control_class.clone());
            let mut assertions = extract_lifecycle_assertions_from_span(
                &tc.revision_a,
                &tc.heading_a,
                &tc.text_a,
                "ha",
            );
            assertions.extend(extract_lifecycle_assertions_from_span(
                &tc.revision_b,
                &tc.heading_b,
                &tc.text_b,
                "hb",
            ));
            let conflicts = detect_conflicts(&assertions);
            assert!(
                conflicts.is_empty(),
                "Hard negative control {} ({}) falsely triggered conflict: {:?}",
                tc.control_id,
                tc.control_class,
                conflicts
            );
        }
        assert_eq!(classes.len(), 7);
    }

    #[test]
    fn test_publication_class_isolation() {
        assert_ne!(
            PublicationClass::ProvisionalObservation,
            PublicationClass::VerifiedDocumentaryEvidence
        );
        assert_ne!(
            PublicationClass::ProvisionalObservation,
            PublicationClass::GoverningAuthority
        );
    }

    #[test]
    fn test_uninformative_prg_prior_has_nonzero_width_and_no_gold_seeding() {
        let prgs = crate::composition::initialize_uninformative_prg_records();
        assert_eq!(prgs.len(), 2);
        for p in &prgs {
            assert!(!p.initialized_from_q01_q10_point_estimates);
            assert_eq!(p.axes.len(), 7);
            for ax in &p.axes {
                assert!(ax.width > 0.0);
            }
        }
    }
}
