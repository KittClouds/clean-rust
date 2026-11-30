//! BONSAI-05 OSG-00 Core Library.

pub mod adapters;
pub mod flat_engine;
pub mod graph_engine;
pub mod journal;
pub mod planner;
pub mod reference;
pub mod scaling;
pub mod schema;
pub mod worlds;

#[cfg(test)]
mod tests {
    use crate::flat_engine::{AggregateFlatEngine, CompleteFlatEngine, OperationalEngine};
    use crate::graph_engine::IndexedGraphEngine;
    use crate::journal::EventJournal;
    use crate::planner::{exact_clairvoyant_oracle_cost, run_world_episode, AcquisitionPolicy};
    use crate::reference::{independent_evaluate_journal, validate_receipt_independently};
    use crate::schema::*;
    use crate::worlds::{audit_structural_split, generate_world_split};
    use std::collections::BTreeMap;

    #[test]
    fn journal_hash_chain_idempotency_and_tamper_detection() {
        let mut j = EventJournal::new();
        assert!(j.append("e1".into(), 1, EventPayload::AdvanceTime { new_time: 5 }));
        assert!(!j.append("e1".into(), 1, EventPayload::AdvanceTime { new_time: 5 })); // duplicate ignored
        assert!(j.append("e2".into(), 5, EventPayload::AdvanceTime { new_time: 10 }));
        let head = j.verify_chain().unwrap();
        assert!(j.verify_against_anchor(&head, 2).is_ok());

        // Tamper payload -> detected!
        let mut tampered = j.clone();
        tampered.events[1].canonical_payload = EventPayload::AdvanceTime { new_time: 99 };
        assert!(tampered.verify_chain().is_err());

        // Truncation -> detected by anchor!
        let mut truncated = j.clone();
        truncated.events.pop();
        assert!(truncated.verify_against_anchor(&head, 2).is_err());
    }

    #[test]
    fn shared_source_collapse_and_unknown_ancestry_rejection() {
        let dev = generate_world_split("dev");
        let w5 = dev.iter().find(|w| w.family == "W05_SharedSourceCorroboration" && w.expected_terminal_kind == "ABSTAIN").unwrap();
        let mut b0 = AggregateFlatEngine::new("B0");
        let mut b1 = CompleteFlatEngine::new("B1");
        let mut c0 = IndexedGraphEngine::new("C0");
        let r_b0 = run_world_episode(&mut b0, w5, AcquisitionPolicy::Greedy, false);
        let r_b1 = run_world_episode(&mut b1, w5, AcquisitionPolicy::Fixed, false);
        let r_c0 = run_world_episode(&mut c0, w5, AcquisitionPolicy::Fixed, false);

        // B0 naively counts documents -> false corroboration!
        assert_eq!(r_b0.receipt.terminal_disposition.kind_tag(), "EXECUTE_FIXTURE");
        // Full semantics (B1 and C0) collapse shared ancestry -> ABSTAIN with exact parity!
        assert_eq!(r_b1.receipt.terminal_disposition.kind_tag(), "ABSTAIN");
        assert_eq!(r_c0.receipt.terminal_disposition.kind_tag(), "ABSTAIN");
        assert_eq!(r_b1.receipt.terminal_state_digest, r_c0.receipt.terminal_state_digest);
        assert!(validate_receipt_independently(&r_c0.receipt, c0.journal()).is_ok());
    }

    #[test]
    fn transitive_invalidation_and_alternative_justification_preservation() {
        let dev = generate_world_split("dev");
        let w6_retract = dev.iter().find(|w| w.family == "W06_SupersessionTransitiveInvalidation" && !w.preserves_alt_justification_on_retract).unwrap();
        let w6_preserve = dev.iter().find(|w| w.family == "W06_SupersessionTransitiveInvalidation" && w.preserves_alt_justification_on_retract).unwrap();

        let mut g1 = IndexedGraphEngine::new("C0");
        let r1 = run_world_episode(&mut g1, w6_retract, AcquisitionPolicy::Fixed, false);
        assert_eq!(r1.receipt.terminal_disposition.kind_tag(), "ABSTAIN");
        for p in &w6_retract.expected_retracted_props {
            assert_eq!(r1.final_projection.prop_states.get(p).copied(), Some(BelnapState::UNKNOWN));
        }

        let mut g2 = IndexedGraphEngine::new("C0");
        let r2 = run_world_episode(&mut g2, w6_preserve, AcquisitionPolicy::Fixed, false);
        assert_eq!(r2.receipt.terminal_disposition.kind_tag(), "EXECUTE_FIXTURE");
        for p in &w6_preserve.expected_preserved_props {
            assert_eq!(r2.final_projection.prop_states.get(p).copied(), Some(BelnapState::SUPPORTED));
        }
    }

    #[test]
    fn cyclic_justification_explicitly_rejected() {
        let mut g = IndexedGraphEngine::new("C0");
        let goal = GoalContract {
            goal_id: "g".into(),
            requested_operation: "op".into(),
            active_scope: "s".into(),
            paths: vec![],
            transition_authority: "a".into(),
            prohibited_operations: vec![],
            conflict_resolution_requires_independent_supermajority: false,
        };
        g.init_world("w", goal, 10, 0);
        let j1 = Justification {
            justification_id: "j1".into(),
            rule_id: "r".into(),
            rule_revision: 1,
            input_literals: vec!["p1".into()],
            input_evidence_ids: vec![],
            output_literal: "p2".into(),
            output_polarity: Polarity::Support,
            required_scope: "s".into(),
            required_authority: None,
            min_independent_witnesses: 1,
            stratum: 1,
        };
        let j2_cyc = Justification {
            justification_id: "j2".into(),
            rule_id: "r".into(),
            rule_revision: 1,
            input_literals: vec!["p2".into()],
            input_evidence_ids: vec![],
            output_literal: "p1".into(),
            output_polarity: Polarity::Support,
            required_scope: "s".into(),
            required_authority: None,
            min_independent_witnesses: 1,
            stratum: 2,
        };
        assert!(g.apply_event("e1".into(), EventPayload::InsertJustification(j1)).is_ok());
        assert!(g.apply_event("e2".into(), EventPayload::InsertJustification(j2_cyc)).is_err());
        assert_eq!(g.rejected_events().len(), 1);
    }

    #[test]
    fn myopic_planning_trap_defeated_by_and_or_planner() {
        let dev = generate_world_split("dev");
        let w3 = dev.iter().find(|w| w.family == "W03_AlternativePaths").unwrap();
        let mut g_greedy = IndexedGraphEngine::new("C1");
        let mut g_path = IndexedGraphEngine::new("D");
        let r_gr = run_world_episode(&mut g_greedy, w3, AcquisitionPolicy::Greedy, false);
        let r_pa = run_world_episode(&mut g_path, w3, AcquisitionPolicy::AndOrPath, false);
        let opt = exact_clairvoyant_oracle_cost(w3).unwrap();
        assert_eq!(r_pa.total_cost, opt);
        assert!(r_pa.total_cost < r_gr.total_cost, "path {} should beat greedy {}", r_pa.total_cost, r_gr.total_cost);
    }

    #[test]
    fn dev_96_full_flat_graph_and_independent_reference_parity() {
        let dev = generate_world_split("dev");
        let eval = generate_world_split("eval");
        let audit = audit_structural_split(&dev, &eval);
        assert_eq!(audit["split_audit_passed"], serde_json::json!(true));

        for w in &dev {
            let mut f = CompleteFlatEngine::new("B1");
            let mut g = IndexedGraphEngine::new("C0");
            let rf = run_world_episode(&mut f, w, AcquisitionPolicy::Fixed, false);
            let rg = run_world_episode(&mut g, w, AcquisitionPolicy::Fixed, false);
            assert_eq!(rf.receipt.terminal_state_digest, rg.receipt.terminal_state_digest, "digest mismatch on {}", w.world_id);
            assert_eq!(rf.receipt.terminal_disposition, rg.receipt.terminal_disposition, "disp mismatch on {}", w.world_id);
            assert_eq!(rg.receipt.terminal_disposition.kind_tag(), w.expected_terminal_kind, "expected kind mismatch on {}", w.world_id);
            let (_, ref_proj) = independent_evaluate_journal(g.journal()).unwrap();
            assert_eq!(ref_proj.semantic_digest(), rg.receipt.terminal_state_digest, "ref mismatch on {}", w.world_id);
            assert!(validate_receipt_independently(&rg.receipt, g.journal()).is_ok());
        }
    }

    #[test]
    fn malformed_evidence_record_rejected() {
        let mut g = IndexedGraphEngine::new("C0");
        g.init_world("w", GoalContract { goal_id: "g".into(), requested_operation: "op".into(), active_scope: "s".into(), paths: vec![], transition_authority: "a".into(), prohibited_operations: vec![], conflict_resolution_requires_independent_supermajority: false }, 10, 0);
        let bad = EvidenceRecord {
            evidence_id: "e_self".into(),
            proposition_id: "p".into(),
            statement_polarity: Polarity::Support,
            epistemic_status: EpistemicStatus::ObservedConfirmed,
            lifecycle_status: LifecycleStatus::Active,
            provider_id: "pr".into(),
            source_identity: "src".into(),
            source_revision: 1,
            source_span: "sp".into(),
            content_digest: "d".into(),
            provenance_ancestors: vec!["e_self".into()], // self-cycle!
            declared_origin_ids: vec![],
            dependence_groups: vec![],
            ancestry_known: true,
            observed_at: 1,
            applicable_from: 10,
            applicable_until: Some(5), // inverted window!
            scope: "s".into(),
            evidence_authority_class: AuthorityClass::OperationalEvidence,
            integrity_status: IntegrityStatus::Verified,
            provider_local_features: BTreeMap::new(),
        };
        assert!(g.apply_event("bad1".into(), EventPayload::InsertEvidence(bad)).is_err());
    }
}
