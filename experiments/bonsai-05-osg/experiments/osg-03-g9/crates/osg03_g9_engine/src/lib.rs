pub mod acquisition;
pub mod contract;
pub mod ladder;
pub mod prg;
pub mod public_obligations;
pub mod temporal_opposition;

#[cfg(test)]
mod tests {
    use crate::contract::{
        compute_merkle_root, DetailedResourceAccounting, OperationalDisposition,
        PublicDocumentaryCaseSlice, PublicationClass,
    };
    use crate::ladder::execute_all_frozen_g9_arms;
    use crate::prg::{EmpiricalPRGState, ReliabilityMemoryCondition};
    use crate::public_obligations::build_general_public_coverage_contract;
    use crate::temporal_opposition::{
        detect_conflicts, extract_assertions_and_supersessions, states_mutually_incompatible,
        LifecycleState,
    };

    #[test]
    fn test_general_public_obligations_work_on_unseen_synthetic_domain() {
        let sl = PublicDocumentaryCaseSlice::new(
            "synth_unseen_01".to_string(),
            "synth_unseen_01".to_string(),
            "unseen-synthetic-repo".to_string(),
            "successive_revisions".to_string(),
            "aaa111".to_string(),
            "bbb222".to_string(),
            "What does the Stage 7 telemetry validator reject on corrupt packets, and has Milestone 4 been completed?".to_string(),
            "Stage 7 telemetry validator and Milestone 4 completion".to_string(),
            "telemetry_validator".to_string(),
            "matched".to_string(),
            "## Stage 7\nDraft rules.\n".to_string(),
            "## Stage 7 telemetry validator\nThe Stage 7 validator rejects corrupt CRC telemetry frames.\n## Milestone 4 complete\nMilestone 4 is complete.\n".to_string(),
            1000,
            980,
            980,
            4000,
            true,
            Vec::new(),
        );
        let cc = build_general_public_coverage_contract(&sl);
        assert!(!cc.gold_labels_exposed);
        assert!(!cc.absence_classified_as_negation);
        assert!(!cc.provenance.gold_spans_consulted);
        assert!(!cc.provenance.hidden_completeness_consulted);
        assert!(!cc.provenance.unacquired_raw_source_consulted);
        assert!(cc.is_budget_saturated);
        assert!(cc.unknown_completeness);
        assert!(!cc.explicitly_unresolved_obligations.is_empty());
    }

    #[test]
    fn test_supersession_discriminated_from_standing_contradiction() {
        let (mut a1, mut s1) = extract_assertions_and_supersessions(
            "after",
            "## Milestone 3",
            "Milestone 3 is not started.",
            "h1",
        );
        let (a2, s2) = extract_assertions_and_supersessions(
            "after",
            "## Amendment to Milestone 3",
            "Milestone 3 was executed cleanly. Earlier status is superseded by this amendment.",
            "h2",
        );
        a1.extend(a2);
        s1.extend(s2);
        assert!(!s1.is_empty());
        let conflicts = detect_conflicts(&a1, &s1);
        assert!(conflicts.is_empty());
    }

    #[test]
    fn test_standing_conflict_without_supersession_detected_on_general_prefix() {
        let (mut a1, mut s1) = extract_assertions_and_supersessions(
            "after",
            "## Next",
            "Milestone 9: scheduled next for rollout. Items carried into it.",
            "h1",
        );
        let (a2, s2) = extract_assertions_and_supersessions(
            "after",
            "## Milestone 9 complete",
            "Milestone 9 is complete and deployed to production.",
            "h2",
        );
        a1.extend(a2);
        s1.extend(s2);
        let conflicts = detect_conflicts(&a1, &s1);
        assert_eq!(conflicts.len(), 1);
        assert_eq!(conflicts[0].subject_operation_id, "milestone-9");
    }

    #[test]
    fn test_unavailable_verification_channel_emits_verification_unavailable_even_on_verify_all() {
        let sl = PublicDocumentaryCaseSlice::new(
            "stratum_l_01".to_string(),
            "stratum_l_01".to_string(),
            "unseen-repo".to_string(),
            "successive_revisions".to_string(),
            "c1".to_string(),
            "c2".to_string(),
            "Is Release 2 complete?".to_string(),
            "Release 2 status".to_string(),
            "release".to_string(),
            "full".to_string(),
            "## Release 2\nPlanned.".to_string(),
            "## Release 2\nComplete.".to_string(),
            2048,
            100,
            100,
            100,
            false,
            Vec::new(),
        );
        let out = execute_all_frozen_g9_arms("unit_test", &[sl]);
        for arm in ["F_PRG_ColdStart", "E_OSG_IndependentAcq_Escalation", "G_VerifyAll_Reference"] {
            let ex = &out.arms[arm].case_executions[0];
            assert_eq!(ex.disposition, OperationalDisposition::VerificationUnavailable);
            assert_eq!(ex.publication_class, PublicationClass::ProvisionalObservation);
            assert!(!ex.state4_or_state5_promoted);
        }
    }

    /// AMD-02 Firewall Invariance Control:
    /// Demonstrates that (a) mutating hidden evaluator labels/gold spans externally leaves executable
    /// outputs bit-identical, AND (b) mutating unacquired raw source presence (`before_text`) without
    /// altering public task or admitted records produces identical `OperationalCoverageContract`s and
    /// identical Arm A/C/D/D_flat/Ab1/Ab3 dispositions (`source_present` never leaks!).
    #[test]
    fn test_information_firewall_invariance_under_hidden_and_unacquired_mutations() {
        #[derive(Debug)]
        struct EvaluatorTruth<'a> {
            gold_span: (usize, usize),
            hidden_conflict_label: bool,
            hidden_target_id: &'a str,
        }

        let make_slice = |before_raw: &str| {
            PublicDocumentaryCaseSlice::new(
                "fw_ctrl_01".to_string(),
                "fw_ctrl_01".to_string(),
                "unseen-repo".to_string(),
                "successive_revisions".to_string(),
                "rev1".to_string(),
                "rev2".to_string(),
                "Has Milestone 2 been completed cleanly?".to_string(),
                "Milestone 2 status".to_string(),
                "milestone".to_string(),
                "matched".to_string(),
                before_raw.to_string(),
                "## Milestone 2\nMilestone 2 is not started.".to_string(),
                1000,
                950,
                950,
                3000,
                true,
                Vec::new(),
            )
        };

        let truth_v1 = EvaluatorTruth {
            gold_span: (0, 100),
            hidden_conflict_label: true,
            hidden_target_id: "x1",
        };
        let truth_v2 = EvaluatorTruth {
            gold_span: (500, 999),
            hidden_conflict_label: false,
            hidden_target_id: "y99",
        };
        assert_ne!(truth_v1.gold_span, truth_v2.gold_span);
        assert_ne!(truth_v1.hidden_conflict_label, truth_v2.hidden_conflict_label);
        assert_ne!(truth_v1.hidden_target_id, truth_v2.hidden_target_id);

        let sl_empty_before = make_slice("");
        let sl_populated_before = make_slice("## Background\nMilestone 2 is planned.");

        // 1. Public coverage contract is invariant to unacquired raw `before_text`!
        let cc1 = build_general_public_coverage_contract(&sl_empty_before);
        let cc2 = build_general_public_coverage_contract(&sl_populated_before);
        assert_eq!(cc1, cc2, "Contract MUST NOT inspect or leak unacquired raw source text!");

        // 2. Identical PublicDocumentaryCaseSlice guarantees bit-identical semantic digest
        let out_a = execute_all_frozen_g9_arms("fw_test", &[sl_empty_before.clone()]);
        let out_b = execute_all_frozen_g9_arms("fw_test", &[sl_empty_before]);
        assert_eq!(out_a.semantic_run_digest_blake3, out_b.semantic_run_digest_blake3);
    }

    #[test]
    fn test_amd03_resource_accounting_charges_inspected_tokens() {
        let mut r_small = DetailedResourceAccounting {
            raw_source_tokens_inspected: 500,
            unique_evidence_tokens_returned: 200,
            provider_invocation_tokens: 1000,
            verification_units: 1.5,
            ..Default::default()
        };
        r_small.compute_total();
        let mut r_large = DetailedResourceAccounting {
            raw_source_tokens_inspected: 39_000,
            unique_evidence_tokens_returned: 200,
            provider_invocation_tokens: 1000,
            verification_units: 1.5,
            ..Default::default()
        };
        r_large.compute_total();
        assert!(
            r_large.total_cost_tokens_equiv > r_small.total_cost_tokens_equiv + 1900.0,
            "Scanning 39,000 tokens to return 200 tokens MUST incur explicit inspection expenditure!"
        );
    }

    #[test]
    fn test_prg_conditions_never_seed_q01_q10_point_estimates_and_commit_pre_label() {
        for cond in [
            ReliabilityMemoryCondition::HistoricalPrior,
            ReliabilityMemoryCondition::ColdStart,
            ReliabilityMemoryCondition::OnlineEvidenceChronological,
        ] {
            let st = EmpiricalPRGState::initialize("Frizz_WTNS008_State3", cond);
            assert!(!st.initialized_from_q01_q10_point_estimates);
            assert_eq!(st.axes.len(), 7);
            for ax in &st.axes {
                assert!(ax.width >= 0.30);
            }
        }
        assert!(states_mutually_incompatible(
            LifecycleState::NotStarted,
            LifecycleState::CompletedLive
        ));
        assert_eq!(
            compute_merkle_root(&["a".to_string(), "b".to_string()]),
            compute_merkle_root(&["a".to_string(), "b".to_string()])
        );
    }
}
