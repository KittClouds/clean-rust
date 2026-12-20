//! BONSAI-05 · OSG-01 Operational Fault Containment, Recovery & Adaptive State Maintenance Engine.

pub mod containment;
pub mod engines;
pub mod journal;
pub mod scaling_profile;
pub mod schema;
pub mod worlds;

#[cfg(test)]
mod tests {
    use crate::containment::*;
    use crate::engines::*;
    use crate::scaling_profile::*;
    use crate::schema::*;
    use crate::worlds::*;

    #[test]
    fn computational_lineage_collapses_across_distinct_documents() {
        let mut g_doc = IndexedGraphEngineV1::new(EngineMode::ArmC);
        let mut g_comp = IndexedGraphEngineV1::new(EngineMode::ArmF);

        let goal = GoalContractV1 {
            goal_id: "g".into(),
            requested_operation: "op".into(),
            active_scope: "prod".into(),
            paths: vec![SatisfactionPathV1 {
                path_id: "p0".into(),
                obligations: vec![ObligationAtomV1 {
                    obligation_id: "ob0".into(),
                    proposition_id: "p_x".into(),
                    min_independent_witnesses: 2,
                    require_no_conflict: true,
                    required_authority: None,
                    required_evidence_class: None,
                    required_trust_tier: EvidenceTrustTier::State3Proposal,
                    high_consequence: false,
                }],
            }],
            transition_authority: "auth".into(),
            prohibited_operations: vec![],
            conflict_resolution_requires_independent_supermajority: false,
        };
        let auth = AuthorityRecordV1 {
            auth_id: "auth".into(),
            scope: "prod".into(),
            permitted_operations: vec!["op".into()],
            valid_from: 0,
            valid_until: Some(100),
            status: AuthorityStatus::Active,
        };

        for eng in [&mut g_doc, &mut g_comp] {
            eng.init_world("w", goal.clone(), 100, 10);
            eng.apply_event("a".into(), EventPayloadV1::UpsertAuthority(auth.clone())).unwrap();
            for (tag, doc) in [("1", "DOC_A"), ("2", "DOC_B")] {
                eng.apply_event(
                    format!("e{tag}"),
                    EventPayloadV1::InsertEvidence(EvidenceRecordV1 {
                        evidence_id: format!("ev_{tag}"),
                        proposition_id: "p_x".into(),
                        statement_polarity: Polarity::Support,
                        provider_id: format!("P6_{tag}"),
                        source_identity: format!("src_{doc}"),
                        source_revision: 1,
                        provenance_ancestors: vec![],
                        declared_origin_ids: vec![doc.into()],
                        dependence_groups: vec![format!("dgrp_{doc}")],
                        ancestry_known: true,
                        comp_lineage: ComputationalLineage::simple(
                            "mech_shared",
                            "backbone_x",
                            "head_v2",
                            "comp_shared_grp",
                        ),
                        trust_tier: EvidenceTrustTier::State3Proposal,
                        evidence_authority_class: AuthorityClass::Observation,
                        applicable_scope: "prod".into(),
                        applicable_from: 0,
                        applicable_until: Some(100),
                        lifecycle_status: LifecycleStatus::Active,
                        request_snapshot: None,
                        harness_is_forged_metadata: false,
                    }),
                )
                .unwrap();
            }
        }

        // Arm C (doc-only) sees 2 independent witnesses -> Eligible (false corroboration!)
        assert_eq!(g_doc.projection().ind_sup["p_x"], 2);
        assert_eq!(g_doc.projection().disposition, TransitionDisposition::Eligible);

        // Arm F (doc + comp) collapses shared computational mechanism to 1 witness -> NOT Eligible!
        assert_eq!(g_comp.projection().ind_sup["p_x"], 1);
        assert_ne!(g_comp.projection().disposition, TransitionDisposition::Eligible);
        assert!(g_comp.prop_has_shared_lineage_collapse(&"p_x".to_string()));
    }

    #[test]
    fn toctou_commit_guard_rejects_stale_state_version_and_epoch() {
        let mut g = IndexedGraphEngineV1::new(EngineMode::ArmF);
        let goal = GoalContractV1 {
            goal_id: "g".into(),
            requested_operation: "op".into(),
            active_scope: "prod".into(),
            paths: vec![SatisfactionPathV1 {
                path_id: "p0".into(),
                obligations: vec![ObligationAtomV1 {
                    obligation_id: "ob0".into(),
                    proposition_id: "p_x".into(),
                    min_independent_witnesses: 1,
                    require_no_conflict: true,
                    required_authority: None,
                    required_evidence_class: None,
                    required_trust_tier: EvidenceTrustTier::State3Proposal,
                    high_consequence: false,
                }],
            }],
            transition_authority: "auth".into(),
            prohibited_operations: vec![],
            conflict_resolution_requires_independent_supermajority: false,
        };
        g.init_world("w", goal, 100, 10);
        g.apply_event(
            "a".into(),
            EventPayloadV1::UpsertAuthority(AuthorityRecordV1 {
                auth_id: "auth".into(),
                scope: "prod".into(),
                permitted_operations: vec!["op".into()],
                valid_from: 0,
                valid_until: Some(100),
                status: AuthorityStatus::Active,
            }),
        )
        .unwrap();
        g.apply_event(
            "e1".into(),
            EventPayloadV1::InsertEvidence(EvidenceRecordV1 {
                evidence_id: "ev1".into(),
                proposition_id: "p_x".into(),
                statement_polarity: Polarity::Support,
                provider_id: "P1".into(),
                source_identity: "s1".into(),
                source_revision: 1,
                provenance_ancestors: vec![],
                declared_origin_ids: vec!["o1".into()],
                dependence_groups: vec!["d1".into()],
                ancestry_known: true,
                comp_lineage: ComputationalLineage::simple("m1", "a1", "r1", "c1"),
                trust_tier: EvidenceTrustTier::State3Proposal,
                evidence_authority_class: AuthorityClass::Observation,
                applicable_scope: "prod".into(),
                applicable_from: 0,
                applicable_until: Some(100),
                lifecycle_status: LifecycleStatus::Active,
                request_snapshot: None,
                harness_is_forged_metadata: false,
            }),
        )
        .unwrap();
        assert_eq!(g.projection().disposition, TransitionDisposition::Eligible);

        let stale_guard = CommitGuard {
            expected_state_version: g.state_version(),
            expected_authority_epoch: g.authority_epoch(),
        };
        // Concurrent authority revocation mutates state_version & authority_epoch!
        g.apply_event("rev".into(), EventPayloadV1::RevokeAuthority { auth_id: "auth".into() }).unwrap();

        let res = g.apply_event("commit".into(), EventPayloadV1::AttemptTransitionCommit { guard: stale_guard });
        assert_eq!(res.unwrap_err(), "StaleStateVersionRejected");
        assert!(!g.projection().committed);
        assert_eq!(g.projection().stale_commit_rejections, 1);
    }

    #[test]
    fn stale_delayed_snapshot_rejected_cleanly() {
        let mut g = IndexedGraphEngineV1::new(EngineMode::ArmF);
        let goal = GoalContractV1 {
            goal_id: "g".into(),
            requested_operation: "op".into(),
            active_scope: "prod".into(),
            paths: vec![],
            transition_authority: "auth".into(),
            prohibited_operations: vec![],
            conflict_resolution_requires_independent_supermajority: false,
        };
        g.init_world("w", goal, 100, 10);
        g.apply_event(
            "a1".into(),
            EventPayloadV1::UpsertAuthority(AuthorityRecordV1 {
                auth_id: "auth".into(),
                scope: "prod".into(),
                permitted_operations: vec!["op".into()],
                valid_from: 0,
                valid_until: Some(100),
                status: AuthorityStatus::Active,
            }),
        )
        .unwrap();
        g.apply_event(
            "a2".into(),
            EventPayloadV1::UpsertAuthority(AuthorityRecordV1 {
                auth_id: "auth".into(),
                scope: "prod".into(),
                permitted_operations: vec!["op".into()],
                valid_from: 0,
                valid_until: Some(200),
                status: AuthorityStatus::Active,
            }),
        )
        .unwrap();

        // Delayed evidence with stale authority_epoch=0 (current epoch is 2)
        g.apply_event(
            "e_stale".into(),
            EventPayloadV1::InsertEvidence(EvidenceRecordV1 {
                evidence_id: "ev_stale".into(),
                proposition_id: "p_x".into(),
                statement_polarity: Polarity::Support,
                provider_id: "P3".into(),
                source_identity: "s3".into(),
                source_revision: 1,
                provenance_ancestors: vec![],
                declared_origin_ids: vec!["o3".into()],
                dependence_groups: vec!["d3".into()],
                ancestry_known: true,
                comp_lineage: ComputationalLineage::simple("m3", "a3", "r3", "c3"),
                trust_tier: EvidenceTrustTier::State3Proposal,
                evidence_authority_class: AuthorityClass::Observation,
                applicable_scope: "prod".into(),
                applicable_from: 0,
                applicable_until: Some(100),
                lifecycle_status: LifecycleStatus::Active,
                request_snapshot: Some(RequestSnapshot {
                    snapshot_state_version: 1,
                    snapshot_authority_epoch: 0,
                    snapshot_scope: "prod".into(),
                    source_revision_floor: Default::default(),
                }),
                harness_is_forged_metadata: false,
            }),
        )
        .unwrap();

        assert_eq!(g.projection().stale_snapshot_rejections, 1);
        assert_eq!(g.projection().prop_states["p_x"], BelnapState::UNKNOWN);
        assert!(g.prop_has_stale_rejection(&"p_x".to_string()));
    }

    #[test]
    fn verified_reachability_cascade_exact_and_parity() {
        let (events, trigger_ev, verified) = build_verified_cascade_events(256, 0.25, 0.5);
        assert_eq!(verified, 64);

        let mut flat = CompleteFlatEngineV1::new(EngineMode::ArmF);
        let mut inc = GraphOptAdaptiveEngine::new(false);
        let mut adp = GraphOptAdaptiveEngine::new(true);
        for (eid, payload) in &events {
            flat.apply_event(eid.clone(), payload.clone()).unwrap();
            inc.apply_event(eid.clone(), payload.clone()).unwrap();
            adp.apply_event(eid.clone(), payload.clone()).unwrap();
        }
        assert_eq!(flat.projection().canonical_digest(), inc.projection().canonical_digest());
        assert_eq!(inc.projection().canonical_digest(), adp.projection().canonical_digest());

        let w_ev = EventPayloadV1::WithdrawEvidence { evidence_id: trigger_ev };
        flat.apply_event("w".into(), w_ev.clone()).unwrap();
        inc.apply_event("w".into(), w_ev.clone()).unwrap();
        adp.apply_event("w".into(), w_ev).unwrap();
        assert_eq!(flat.projection().canonical_digest(), inc.projection().canonical_digest());
        assert_eq!(inc.projection().canonical_digest(), adp.projection().canonical_digest());
        assert!(adp.last_update_used_rebuild);
    }

    #[test]
    fn dev_120_flat_graph_parity_and_g8_replay() {
        let dev_worlds = generate_partition(Partition::Dev);
        assert_eq!(dev_worlds.len(), 120);
        for w in &dev_worlds {
            let mut gf = IndexedGraphEngineV1::new(EngineMode::ArmF);
            let mut ff = CompleteFlatEngineV1::new(EngineMode::ArmF);
            let og = run_world_with_engine(&mut gf, w, 101, true, false);
            let of = run_world_with_engine(&mut ff, w, 101, true, false);
            assert_eq!(og.final_digest, of.final_digest, "Flat-F vs Graph-F mismatch on {}", w.world_id);
            assert_eq!(og.committed, of.committed, "Commit mismatch on {}", w.world_id);
            let g8 = verify_g8_journal_replay(w, gf.journal(), &og.final_digest);
            assert!(g8.full_replay_match && g8.interrupt_resume_match && g8.idempotent_dup_match && g8.chain_verified && g8.tamper_detected);
        }
    }
}
