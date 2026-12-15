use orraea_foundation::{
    AccessTier, CapsuleCreateRequest, CapsuleDocument, CapsuleResumeRequest, CapsuleRetentionPolicy,
    CapsuleStatus, ContinuityEpistemicStatus, ContinuityItem, ContinuityItemCategory, Database,
    DatabaseContinuityExt, DatabaseMemoryExt, DatabaseMindExt, DependencyRole, DomainDefinition,
    DomainKind, EvidentialState, ExecutionState, ExperienceKind, Family, FamilyData,
    FunctionalExecStatus, IsolationMode, Lifecycle, MaintenanceJobStatus, MaintenanceState,
    MemberRole, MembershipChange, PersonaProfile, PinMode, PrincipalKind, RecordEnvelope,
    RecordKey, RecordMutation, RecordRef, RequestActor, RetentionClass, SideEffectClass,
    SourceKind, TypedChangeSet,
};
use orraea_mind::{
    AssertionModality, AssertionPolarity, CapabilityCheckOutcome, CapabilityInvocationInput,
    CapabilityRegistration, ConsolidationIntent, ConsolidationOutcome, ExecutionDisposition,
    ExperienceInput, ExperienceOutcomeClass, JustificationGroupInput, JustificationPolarity,
    LivingMindFacade, MaintenanceOperationKind, MaintenanceTickOptions, MindError,
    NativeOperationKind, NegativeAbsenceState, NegativeDependencySpec, ObservationCorrespondenceKey,
    ObservationInput, PremiseBindingInput, ProcedureSpec, ProcedureStep, TaskBlocker,
    TaskCheckpoint, TaskCreateInput, TaskDependencySpec, TaskStatus, ViewDefinition,
    ViewDomainTemplate,
};
use orraea_recall::{AccessPolicy, OutputProfile, RecallRequest, build_domain_representations, execute_recall};
use tempfile::TempDir;

fn setup_db() -> (TempDir, Database, RequestActor, RequestActor, RequestActor) {
    let dir = TempDir::new().unwrap();
    let mut db = Database::open(dir.path().join("orraea-mind-test.sqlite")).unwrap();
    let owner = RequestActor {
        principal_id: "owner".into(),
        domain_id: "research".into(),
    };
    db.create_domain(&DomainDefinition {
        domain_id: "research".into(),
        kind: DomainKind::ScientificLibrary,
        display_name: "Research".into(),
        isolation: IsolationMode::SharedDatabase,
        policy_version: 1,
        owner_principal_id: "owner".into(),
        owner_kind: PrincipalKind::Human,
        idempotency_key: "dom-research".into(),
        commit_id: "c-dom-research".into(),
    })
    .unwrap();
    db.change_membership(
        &owner,
        &MembershipChange {
            event_id: "m-reader".into(),
            domain_id: "research".into(),
            principal_id: "peer_reader".into(),
            principal_kind: PrincipalKind::Agent,
            role: MemberRole::Reader,
            scopes: vec!["library:read".into()],
            active: true,
            idempotency_key: "m-reader".into(),
            commit_id: "c-m-reader".into(),
        },
    )
    .unwrap();
    db.change_membership(
        &owner,
        &MembershipChange {
            event_id: "m-outsider".into(),
            domain_id: "research".into(),
            principal_id: "private_author".into(),
            principal_kind: PrincipalKind::Human,
            role: MemberRole::Editor,
            scopes: vec!["library:write".into(), "library:read".into()],
            active: true,
            idempotency_key: "m-private-author".into(),
            commit_id: "c-m-pa".into(),
        },
    )
    .unwrap();
    let peer = RequestActor {
        principal_id: "peer_reader".into(),
        domain_id: "research".into(),
    };
    let private_author = RequestActor {
        principal_id: "private_author".into(),
        domain_id: "research".into(),
    };
    (dir, db, owner, peer, private_author)
}

#[allow(clippy::too_many_arguments)]
fn publish_source_doc(
    db: &mut Database,
    actor: &RequestActor,
    local_id: &str,
    rev: &str,
    expected_rev: Option<&str>,
    access_tier: AccessTier,
    lifecycle: Lifecycle,
    text: &str,
) -> RecordRef {
    let full_rev = format!("{local_id}-{rev}");
    let full_expected = expected_rev.map(|e| format!("{local_id}-{e}"));
    db.publish(
        actor,
        &TypedChangeSet {
            commit_id: format!("c-src-{local_id}-{rev}"),
            idempotency_key: format!("idem-src-{local_id}-{rev}"),
            records: vec![RecordMutation {
                key: RecordKey::new(&actor.domain_id, local_id),
                revision_id: full_rev.clone(),
                expected_current_revision_id: full_expected,
                format_id: "text/utf-8".into(),
                schema_id: "orraea/source-doc/v1".into(),
                payload: text.as_bytes().to_vec(),
                envelope: RecordEnvelope {
                    schema_version: 1,
                    lifecycle,
                    access_tier,
                    owner_principal_id: actor.principal_id.clone(),
                    branch_id: None,
                    title: format!("Source {local_id}"),
                    family_data: FamilyData::Source {
                        kind: SourceKind::Document,
                        media_type: "text/utf-8".into(),
                        external_key: Some(local_id.to_owned()),
                        source_uri: None,
                        source_digest: None,
                        parent: None,
                    },
                    authority_evidence: None,
                    authority_rationale: None,
                },
                source_bindings: vec![],
                temporal_coordinates: vec![],
            }],
            relations: vec![],
            cross_domain_grants: vec![],
            external_references: vec![],
            legacy_mappings: vec![],
        },
    )
    .unwrap();
    RecordRef {
        key: RecordKey::new(&actor.domain_id, local_id),
        revision_id: full_rev,
    }
}

#[allow(clippy::too_many_arguments)]
fn obs_input(
    local_id: &str,
    statement: &str,
    entity: &str,
    pred: &str,
    val: &str,
    polarity: AssertionPolarity,
    modality: AssertionModality,
    witness_origin: &str,
    source_ref: Option<RecordRef>,
    valid_start: Option<i64>,
    valid_end: Option<i64>,
    intent: ConsolidationIntent,
    target_ref: Option<RecordRef>,
    idem: &str,
) -> ObservationInput {
    ObservationInput {
        local_id: local_id.into(),
        title: format!("{entity}.{pred} = {val}"),
        statement_text: statement.into(),
        correspondence: ObservationCorrespondenceKey {
            scope: "study-a".into(),
            identity_label: entity.into(),
            role: "subject".into(),
            predicate: pred.into(),
            value: val.into(),
            polarity,
            modality,
            branch_id: None,
            holder_id: None,
            disclosure_ordinal: None,
        },
        access_tier: AccessTier::DomainShared,
        source_ref,
        source_span: Some((0, 12)),
        witness_origin_id: witness_origin.into(),
        event_valid_start_ms: valid_start,
        event_valid_end_ms: valid_end,
        observed_unix_ms: 1_000,
        recorded_unix_ms: 1_000,
        intent,
        target_ref,
        authority_evidence: None,
        rationale: "contract test".into(),
        idempotency_key: idem.into(),
    }
}

#[test]
fn scenario_a_and_b_consolidation_correspondence_supersession_and_late_historical() {
    let (_dir, mut db, owner, _peer, _pa) = setup_db();
    let s1 = publish_source_doc(&mut db, &owner, "doc-1", "r1", None, AccessTier::DomainShared, Lifecycle::Proposed, "Kira moved to Lyon in May.");
    let s2 = publish_source_doc(&mut db, &owner, "doc-2", "r1", None, AccessTier::DomainShared, Lifecycle::Proposed, "Witness confirms Kira lives in Lyon.");

    let mut mind = LivingMindFacade::new(&mut db);

    // 1. NewObservation
    let r1 = mind
        .consolidate_observation(
            &owner,
            &obs_input(
                "obs-1",
                "Kira works at Lyon Lab.",
                "Kira",
                "workplace",
                "Lyon Lab",
                AssertionPolarity::Positive,
                AssertionModality::Established,
                "doc-1",
                Some(s1.clone()),
                Some(200),
                Some(300),
                ConsolidationIntent::AutoCorrespondence,
                None,
                "k1",
            ),
        )
        .unwrap();
    assert_eq!(r1.outcome, ConsolidationOutcome::NewObservation);
    let r1_ref = r1.resulting_ref.clone().unwrap();

    // 2. Duplicate (exact same witness/digest)
    let r_dup = mind
        .consolidate_observation(
            &owner,
            &obs_input(
                "obs-dup",
                "Kira works at Lyon Lab.",
                "Kira",
                "workplace",
                "Lyon Lab",
                AssertionPolarity::Positive,
                AssertionModality::Established,
                "doc-1",
                Some(s1.clone()),
                Some(200),
                Some(300),
                ConsolidationIntent::AutoCorrespondence,
                None,
                "k2",
            ),
        )
        .unwrap();
    assert_eq!(r_dup.outcome, ConsolidationOutcome::Duplicate);

    // 3. AdditionalWitness (different witness/source confirming equal content)
    let r_wit = mind
        .consolidate_observation(
            &owner,
            &obs_input(
                "obs-wit",
                "Kira works at Lyon Lab.",
                "Kira",
                "workplace",
                "Lyon Lab",
                AssertionPolarity::Positive,
                AssertionModality::Established,
                "doc-2",
                Some(s2.clone()),
                Some(200),
                Some(300),
                ConsolidationIntent::AutoCorrespondence,
                None,
                "k3",
            ),
        )
        .unwrap();
    assert_eq!(r_wit.outcome, ConsolidationOutcome::AdditionalWitness);

    // 4. Quoted -> fails closed to Unresolved
    let r_q = mind
        .consolidate_observation(
            &owner,
            &obs_input(
                "obs-quoted",
                "Someone joked Kira works in Paris.",
                "Kira",
                "workplace",
                "Paris",
                AssertionPolarity::Positive,
                AssertionModality::Quoted,
                "doc-2",
                Some(s2.clone()),
                Some(250),
                Some(260),
                ConsolidationIntent::AutoCorrespondence,
                None,
                "k4",
            ),
        )
        .unwrap();
    assert_eq!(r_q.outcome, ConsolidationOutcome::Unresolved);

    // 5. ExplicitRefinement
    let r_ref = mind
        .consolidate_observation(
            &owner,
            &obs_input(
                "obs-ref",
                "Kira works at Lyon Lab Building C.",
                "Kira",
                "workplace",
                "Lyon Lab Building C",
                AssertionPolarity::Positive,
                AssertionModality::Established,
                "doc-2",
                Some(s2.clone()),
                Some(200),
                Some(300),
                ConsolidationIntent::ExplicitRefinement,
                Some(r1_ref.clone()),
                "k5",
            ),
        )
        .unwrap();
    assert_eq!(r_ref.outcome, ConsolidationOutcome::Refinement);

    // 6. Conflicting overlapping claim preserved without silent erase
    let r_cnf = mind
        .consolidate_observation(
            &owner,
            &obs_input(
                "obs-cnf",
                "Kira does NOT work at Lyon Lab.",
                "Kira",
                "workplace",
                "Lyon Lab",
                AssertionPolarity::ExplicitDenial,
                AssertionModality::Established,
                "doc-2",
                Some(s2.clone()),
                Some(210),
                Some(290),
                ConsolidationIntent::AutoCorrespondence,
                None,
                "k6",
            ),
        )
        .unwrap();
    assert_eq!(r_cnf.outcome, ConsolidationOutcome::Conflict);
    assert!(!r_cnf.conflict_refs.is_empty());

    // 7. Scenario B: ExplicitSupersession advances to newer valid state (t=400..500),
    //    then a late report about t=50..100 MUST NOT overwrite current state (400..500)!
    let r_sup = mind
        .consolidate_observation(
            &owner,
            &obs_input(
                "obs-1",
                "Kira relocated to Geneva Lab.",
                "Kira",
                "workplace",
                "Geneva Lab",
                AssertionPolarity::Positive,
                AssertionModality::Established,
                "doc-2",
                Some(s2.clone()),
                Some(400),
                Some(500),
                ConsolidationIntent::ExplicitSupersession,
                Some(r1_ref.clone()),
                "k7",
            ),
        )
        .unwrap();
    assert_eq!(r_sup.outcome, ConsolidationOutcome::Supersession);
    let current_head = r_sup.resulting_ref.clone().unwrap();

    // Late report for earlier window t=50..100 targeting same slot: preserves current head!
    let r_late = mind
        .consolidate_observation(
            &owner,
            &obs_input(
                "obs-late-hist",
                "Earlier in 2020 Kira interned at Nice Lab.",
                "Kira",
                "workplace",
                "Nice Lab",
                AssertionPolarity::Positive,
                AssertionModality::Established,
                "doc-1",
                Some(s1.clone()),
                Some(50),
                Some(100),
                ConsolidationIntent::ExplicitCorrection,
                Some(current_head.clone()),
                "k8",
            ),
        )
        .unwrap();
    assert_eq!(r_late.outcome, ConsolidationOutcome::Supersession);
    assert!(r_late.preserved_historical_refs.contains(&current_head));
    // Verify current head of obs-1 is STILL Geneva Lab, not overwritten by Nice Lab!
    let obs1_head = mind.db.read_current(&owner, &RecordKey::new("research", "obs-1")).unwrap();
    assert_eq!(obs1_head.revision_id, current_head.revision_id);

    // 8. ExplicitWithdrawal non-destructively withdraws while keeping doc-1 raw bytes intact!
    let r_wd = mind
        .consolidate_observation(
            &owner,
            &obs_input(
                "obs-wd",
                "Retract erroneous workplace entry.",
                "Kira",
                "workplace",
                "Geneva Lab",
                AssertionPolarity::Positive,
                AssertionModality::Established,
                "doc-2",
                Some(s2),
                Some(400),
                Some(500),
                ConsolidationIntent::ExplicitWithdrawal,
                Some(current_head),
                "k9",
            ),
        )
        .unwrap();
    assert_eq!(r_wd.outcome, ConsolidationOutcome::Withdrawal);
    let doc1_still_there = mind.db.read_current(&owner, &RecordKey::new("research", "doc-1")).unwrap();
    assert_eq!(doc1_still_there.payload, b"Kira moved to Lyon in May.");
}

#[test]
fn scenario_c_and_d_living_evidence_retraction_cycles_and_negative_deps() {
    let (_dir, mut db, owner, _peer, _pa) = setup_db();
    let e1 = publish_source_doc(&mut db, &owner, "ev-1", "r1", None, AccessTier::DomainShared, Lifecycle::Proposed, "Measurement alpha recorded.");
    let e2 = publish_source_doc(&mut db, &owner, "ev-2", "r1", None, AccessTier::DomainShared, Lifecycle::Proposed, "Backup measurement beta.");
    let e_opp = publish_source_doc(&mut db, &owner, "ev-opp", "r1", None, AccessTier::DomainShared, Lifecycle::Proposed, "Counter-observation contradicts claim.");

    let mut mind = LivingMindFacade::new(&mut db);

    let claim_b = mind.publish_claim(&owner, "claim-b", "claim-b-r1", None, AccessTier::DomainShared, None, "Sensor B calibrated", "positive", "pc1").unwrap();
    let claim_a = mind.publish_claim(&owner, "claim-a", "claim-a-r1", None, AccessTier::DomainShared, None, "Pipeline A ready", "positive", "pc2").unwrap();
    let claim_c = mind.publish_claim(&owner, "claim-c", "claim-c-r1", None, AccessTier::DomainShared, None, "System has alternate support", "positive", "pc3").unwrap();

    // Claim B <- e1; Claim A <- Claim B; Claim C <- (Claim B) OR (e2), plus opposing e_opp test
    mind.evidence_attach(
        &owner,
        &claim_b,
        &JustificationGroupInput {
            justification_local_id: "j-b1".into(),
            polarity: JustificationPolarity::Supports,
            access_tier: AccessTier::DomainShared,
            title: "Direct e1 support".into(),
            premises: vec![PremiseBindingInput {
                target: e1.clone(),
                role: DependencyRole::Consumed,
                pin_mode: PinMode::CurrentHead,
            }],
            cited_claims: vec![],
            negative_deps: vec![],
            rationale: "sensor witness".into(),
        },
        "ea1",
    )
    .unwrap();

    let eval_a = mind
        .evidence_attach(
            &owner,
            &claim_a,
            &JustificationGroupInput {
                justification_local_id: "j-a1".into(),
                polarity: JustificationPolarity::Supports,
                access_tier: AccessTier::DomainShared,
                title: "Derived from Claim B".into(),
                premises: vec![],
                cited_claims: vec![claim_b.clone()],
                negative_deps: vec![],
                rationale: "transitive derivation".into(),
            },
            "ea2",
        )
        .unwrap();
    assert_eq!(eval_a.evidential_state, EvidentialState::Supported);

    // Cycle rejection: Claim B cannot cite Claim A!
    let cyc = mind.evidence_attach(
        &owner,
        &claim_b,
        &JustificationGroupInput {
            justification_local_id: "j-cyc".into(),
            polarity: JustificationPolarity::Supports,
            access_tier: AccessTier::DomainShared,
            title: "Circular cite".into(),
            premises: vec![],
            cited_claims: vec![claim_a.clone()],
            negative_deps: vec![],
            rationale: "should fail".into(),
        },
        "ea-cyc",
    );
    assert!(matches!(cyc, Err(MindError::JustificationCycle(_))));

    // Claim C has TWO disjunctive justifications: J1(e1) and J2(e2), AND later opposing e_opp
    mind.evidence_attach(
        &owner,
        &claim_c,
        &JustificationGroupInput {
            justification_local_id: "j-c1".into(),
            polarity: JustificationPolarity::Supports,
            access_tier: AccessTier::DomainShared,
            title: "Alt 1".into(),
            premises: vec![PremiseBindingInput {
                target: e1.clone(),
                role: DependencyRole::Consumed,
                pin_mode: PinMode::CurrentHead,
            }],
            cited_claims: vec![],
            negative_deps: vec![],
            rationale: "alt 1".into(),
        },
        "ea3",
    )
    .unwrap();
    let eval_c = mind
        .evidence_attach(
            &owner,
            &claim_c,
            &JustificationGroupInput {
                justification_local_id: "j-c2".into(),
                polarity: JustificationPolarity::Supports,
                access_tier: AccessTier::DomainShared,
                title: "Alt 2".into(),
                premises: vec![PremiseBindingInput {
                    target: e2,
                    role: DependencyRole::Consumed,
                    pin_mode: PinMode::CurrentHead,
                }],
                cited_claims: vec![],
                negative_deps: vec![],
                rationale: "alt 2".into(),
            },
            "ea4",
        )
        .unwrap();
    assert_eq!(eval_c.evidential_state, EvidentialState::Supported);

    // Retract e1 -> Claim B & Claim A transition to Unknown, Claim C stays Supported (J2 intact),
    // and incremental closure matches full_recompute_oracle!
    let ret = mind.retract_evidence(&owner, &e1, "calibration drift", "ret-e1").unwrap();
    assert!(ret.oracle_agreement, "incremental closure must match full recompute oracle");
    assert_eq!(mind.claim_read(&owner, &claim_b).unwrap().evidential_state, EvidentialState::Unknown);
    assert_eq!(mind.claim_read(&owner, &claim_a).unwrap().evidential_state, EvidentialState::Unknown);
    assert_eq!(mind.claim_read(&owner, &claim_c).unwrap().evidential_state, EvidentialState::Supported);

    // Attach opposing justification to Claim C -> BothSupportedAndRefuted!
    let eval_both = mind
        .evidence_attach(
            &owner,
            &claim_c,
            &JustificationGroupInput {
                justification_local_id: "j-c-opp".into(),
                polarity: JustificationPolarity::Opposes,
                access_tier: AccessTier::DomainShared,
                title: "Counter-observation".into(),
                premises: vec![PremiseBindingInput {
                    target: e_opp,
                    role: DependencyRole::Consumed,
                    pin_mode: PinMode::CurrentHead,
                }],
                cited_claims: vec![],
                negative_deps: vec![],
                rationale: "dispute".into(),
            },
            "ea5",
        )
        .unwrap();
    assert_eq!(eval_both.evidential_state, EvidentialState::BothSupportedAndRefuted);

    // Scenario D: Negative absence dependency ("no adverse-event in clinical_scope")
    let neg_claim = mind
        .publish_claim(
            &owner,
            "claim-safe",
            "claim-safe-r1",
            None,
            AccessTier::DomainShared,
            None,
            "Trial cohort has zero reported adverse events",
            "positive",
            "pc-neg",
        )
        .unwrap();
    let eval_neg_1 = mind
        .evidence_attach(
            &owner,
            &neg_claim,
            &JustificationGroupInput {
                justification_local_id: "j-neg-1".into(),
                polarity: JustificationPolarity::Supports,
                access_tier: AccessTier::DomainShared,
                title: "Negative absence check".into(),
                premises: vec![],
                cited_claims: vec![],
                negative_deps: vec![NegativeDependencySpec {
                    scope_tag: "clinical_scope".into(),
                    target_family: Some(Family::Source),
                    predicate: "absent".into(),
                    excluded_marker: "adverse-event".into(),
                    expected_count: 0,
                    policy_version: 1,
                }],
                rationale: "valid while zero adverse events".into(),
            },
            "ea-neg",
        )
        .unwrap();
    assert_eq!(eval_neg_1.evidential_state, EvidentialState::Supported);
    assert_eq!(
        eval_neg_1.justification_groups[0].negative_checks[0].1,
        NegativeAbsenceState::VerifiedAbsent
    );

    // Publish an adverse-event document in clinical_scope and revalidate scope -> invalidates neg_claim!
    let adv = publish_source_doc(
        mind.db,
        &owner,
        "clinical-report-2",
        "r1",
        None,
        AccessTier::DomainShared,
        Lifecycle::Proposed,
        "clinical_scope: observed adverse-event mild rash.",
    );
    let rev_neg = mind
        .revalidate_affected_closure(&owner, &adv.key, Some("clinical_scope"))
        .unwrap();
    assert!(rev_neg.oracle_agreement);
    let eval_neg_2 = mind.claim_read(&owner, &neg_claim).unwrap();
    assert_eq!(eval_neg_2.evidential_state, EvidentialState::Unknown);
    assert_eq!(
        eval_neg_2.justification_groups[0].negative_checks[0].1,
        NegativeAbsenceState::InvalidatedByRecord
    );
}

#[test]
fn scenario_e_and_k_mental_atlas_views_acl_isolation_and_recall_dedup() {
    let (_dir, mut db, owner, peer, private_author) = setup_db();
    let pub_doc = publish_source_doc(
        &mut db,
        &owner,
        "note-shared",
        "r1",
        None,
        AccessTier::DomainShared,
        Lifecycle::Proposed,
        "Shared atlas benchmark metric latency is 0.91 ms.",
    );
    // Private note owned by `private_author`: MUST NEVER appear in owner's DomainShared view or peer recall!
    let _priv_doc = publish_source_doc(
        &mut db,
        &private_author,
        "note-secret",
        "r1",
        None,
        AccessTier::Private,
        Lifecycle::Proposed,
        "Top secret private benchmark credential key-secret.",
    );

    let view = {
        let mut mind = LivingMindFacade::new(&mut db);
        let v = mind
            .view_create(
                &owner,
                &ViewDefinition {
                    view_local_id: "view-shared-notes".into(),
                    title: "Shared Notes View".into(),
                    template: ViewDomainTemplate::ScientistNotebookWorkspace { author_filter: None },
                    audience_access_tier: AccessTier::DomainShared,
                    families: vec![Family::Source],
                    max_items: 16,
                    include_supporting_evidence: true,
                },
                "vc1",
            )
            .unwrap();
        assert!(v.current_ready);
        assert_eq!(v.payload.items.len(), 1);
        assert_eq!(v.payload.items[0].reference, pub_doc);
        assert!(!v.payload.rendered_text.contains("key-secret"));

        // Peer can read DomainShared view safely without seeing Private note
        let peer_view = mind.view_read(&peer, "view-shared-notes", false).unwrap();
        assert!(!peer_view.payload.rendered_text.contains("note-secret"));

        // Modify pub_doc (r2) and run revalidation -> view marks Stale and view_read(..., false) FAILS CLOSED!
        let _pub_r2 = publish_source_doc(
            mind.db,
            &owner,
            "note-shared",
            "r2",
            Some("r1"),
            AccessTier::DomainShared,
            Lifecycle::Proposed,
            "Updated shared atlas benchmark metric latency is 0.78 ms.",
        );
        let reval = mind.revalidate_affected_closure(&owner, &pub_doc.key, None).unwrap();
        assert!(!reval.stale_marked_artifacts.is_empty());
        assert!(matches!(
            mind.view_read(&owner, "view-shared-notes", false),
            Err(MindError::StaleConflict(_))
        ));
        v
    };

    // Recall integration: under CurrentOnly, stale KnowledgeView is excluded from recall!
    build_domain_representations(&mut db, &owner, "rep-1", None, false).unwrap();
    let mut rreq = RecallRequest::simple("research", "Shared Notes View benchmark latency");
    rreq.access_policy = AccessPolicy::CurrentOnly;
    rreq.budgets.enable_numerical = false;
    rreq.profile = OutputProfile::LibraryEvidence;
    let pkt_stale = execute_recall(&db, &owner, &rreq, None, None).unwrap();
    assert!(!pkt_stale.context_blocks.iter().any(|b| b.key.local_id == "view-shared-notes"));

    // Refresh view -> becomes Current again and Recall picks up updated Current KnowledgeView without private leak
    let refreshed = {
        let mut mind = LivingMindFacade::new(&mut db);
        let ref_v = mind
            .view_refresh(&owner, "view-shared-notes", Some(&view.view_ref.revision_id), "vr1")
            .unwrap();
        assert!(ref_v.current_ready);
        assert!(ref_v.payload.rendered_text.contains("0.78 ms"));
        ref_v
    };
    assert!(!refreshed.payload.rendered_text.contains("key-secret"));

    build_domain_representations(&mut db, &owner, "rep-2", None, false).unwrap();
    let pkt_cur = execute_recall(&db, &owner, &rreq, None, None).unwrap();
    // Neither block nor handle in peer/owner recall may contain private secret!
    assert!(!pkt_cur.context_blocks.iter().any(|b| b.key.local_id == "note-secret"));
    let pkt_peer = execute_recall(&db, &peer, &rreq, None, None).unwrap();
    assert!(!pkt_peer.context_blocks.iter().any(|b| b.source_excerpt.contains("key-secret")));
}

#[test]
fn scenario_f_functional_memory_contracts_reuse_and_invalidation() {
    let (_dir, mut db, owner, peer, _pa) = setup_db();
    let s1 = publish_source_doc(&mut db, &owner, "rep-src", "r1", None, AccessTier::DomainShared, Lifecycle::Proposed, "Metric report data v1.");

    let mut mind = LivingMindFacade::new(&mut db);
    let cap_ref = mind
        .capability_register(
            &owner,
            &CapabilityRegistration {
                local_id: "cap-verify-manifest".into(),
                revision_id: "c1".into(),
                operation_id: "verify_manifest_integrity".into(),
                implementation_id: "rust-sha256-v1".into(),
                version: "1.0.0".into(),
                native_op: NativeOperationKind::ManifestIntegrityVerify,
                access_tier: AccessTier::DomainShared,
                allowed_domain_scopes: vec!["research".into()],
                side_effect_class: SideEffectClass::DerivedDomainWrite,
                reusable: true,
                input_schema_tag: "source_manifest/v1".into(),
                output_schema_tag: "integrity_receipt/v1".into(),
                known_limitations: vec!["single-domain".into()],
            },
            "capreg-1",
        )
        .unwrap();

    // Schema mismatch -> Incompatible
    let (chk_bad, _) = mind
        .capability_check(&owner, &cap_ref, "wrong_schema/v9", std::slice::from_ref(&s1))
        .unwrap();
    assert_eq!(chk_bad.outcome, CapabilityCheckOutcome::Incompatible);

    // Reader without write role invoking DerivedDomainWrite -> Denied!
    let denied = mind
        .capability_invoke(
            &peer,
            &CapabilityInvocationInput {
                capability_ref: cap_ref.clone(),
                expected_schema_tag: "source_manifest/v1".into(),
                input_refs: vec![s1.clone()],
                output_local_id: Some("out-denied".into()),
                idempotency_key: "inv-denied".into(),
                allow_reuse: true,
            },
        )
        .unwrap();
    assert_eq!(denied.disposition, ExecutionDisposition::DeniedOrIncompatible);
    assert_eq!(denied.status, FunctionalExecStatus::Denied);

    // First owner execution -> ExecutedFresh
    let first = mind
        .capability_invoke(
            &owner,
            &CapabilityInvocationInput {
                capability_ref: cap_ref.clone(),
                expected_schema_tag: "source_manifest/v1".into(),
                input_refs: vec![s1.clone()],
                output_local_id: Some("out-m1".into()),
                idempotency_key: "inv-1".into(),
                allow_reuse: true,
            },
        )
        .unwrap();
    assert_eq!(first.disposition, ExecutionDisposition::ExecutedFresh);

    // Second identical call -> ReusedCached (ZERO recomputation!)
    let second = mind
        .capability_invoke(
            &owner,
            &CapabilityInvocationInput {
                capability_ref: cap_ref.clone(),
                expected_schema_tag: "source_manifest/v1".into(),
                input_refs: vec![s1.clone()],
                output_local_id: Some("out-m2".into()),
                idempotency_key: "inv-2".into(),
                allow_reuse: true,
            },
        )
        .unwrap();
    assert_eq!(second.disposition, ExecutionDisposition::ReusedCached);
    assert_eq!(second.output_ref, first.output_ref);

    // Mutate s1 -> r2 -> dependency digest changes -> ExecutedFresh again!
    let s1_v2 = publish_source_doc(mind.db, &owner, "rep-src", "r2", Some("r1"), AccessTier::DomainShared, Lifecycle::Proposed, "Metric report data v2.");
    let third = mind
        .capability_invoke(
            &owner,
            &CapabilityInvocationInput {
                capability_ref: cap_ref.clone(),
                expected_schema_tag: "source_manifest/v1".into(),
                input_refs: vec![s1_v2],
                output_local_id: Some("out-m3".into()),
                idempotency_key: "inv-3".into(),
                allow_reuse: true,
            },
        )
        .unwrap();
    assert_eq!(third.disposition, ExecutionDisposition::ExecutedFresh);
    assert_ne!(third.input_digest, first.input_digest);

    // Procedure spec round-trip
    mind.procedure_register(
        &owner,
        &ProcedureSpec {
            procedure_id: "proc-closeout".into(),
            title: "Verify & Summarize".into(),
            version: "1.0.0".into(),
            steps: vec![ProcedureStep {
                step_id: "step-1".into(),
                capability_ref: cap_ref,
                expected_schema_tag: "source_manifest/v1".into(),
                halt_on_failure: true,
            }],
        },
        "proc-1",
    )
    .unwrap();
    let proc_read = mind.procedure_read(&owner, "proc-closeout").unwrap();
    assert_eq!(proc_read.steps.len(), 1);
}

#[test]
fn scenario_g_h_i_j_experiential_tasks_lifeboat_and_maintenance_crash_recovery() {
    let (_dir, mut db, owner, _peer, _pa) = setup_db();
    let src = publish_source_doc(&mut db, &owner, "spec-1", "r1", None, AccessTier::DomainShared, Lifecycle::Proposed, "Initial design specification.");

    // Create a Lifeboat capsule with explicit PersonaProfile
    let cap_key = RecordKey::new("research", "cap-alpha");
    let cap_ref = RecordRef {
        key: cap_key.clone(),
        revision_id: "cap-r1".into(),
    };
    db.capsule_create(
        &owner,
        &CapsuleCreateRequest {
            key: cap_key,
            revision_id: "cap-r1".into(),
            access_tier: AccessTier::DomainShared,
            title: "Project Alpha Capsule".into(),
            document: CapsuleDocument {
                schema_version: 1,
                capsule_id: "cap-alpha".into(),
                project_id: "proj-alpha".into(),
                curator_principal_id: "owner".into(),
                collaborator_principals: vec![],
                status: CapsuleStatus::Active,
                archive_rationale: None,
                persona_profile: PersonaProfile {
                    communication_style: "exact, zero-fluff".into(),
                    intellectual_dispositions: vec!["verify every digest on disk".into()],
                    agent_role: "Living Mind Architect".into(),
                    responsibilities: vec!["consolidation".into(), "revalidation".into()],
                    working_identity: "Alpha Engineer".into(),
                },
                project_orientation: "Living Mind Block III".into(),
                execution_state: ExecutionState {
                    current_focus: "Continuity verification".into(),
                    active_branch: Some("main".into()),
                    open_questions: vec![],
                    next_actions: vec!["Complete Scenario I".into()],
                    latest_checkpoint_id: None,
                },
                attached_sessions: vec![],
                forked_from: None,
                merged_from: vec![],
                retention_policy: CapsuleRetentionPolicy::default(),
                items: vec![ContinuityItem {
                    item_id: "core-persona-rule".into(),
                    category: ContinuityItemCategory::Obligation,
                    epistemic_status: ContinuityEpistemicStatus::ObservedFact,
                    retention_class: RetentionClass::Core,
                    summary: "Preserve persona without claiming model continuity".into(),
                    detail: None,
                    rationale: None,
                    protected: true,
                    retired: false,
                    retirement_rationale: None,
                    inherited_from: None,
                    references: vec![src.clone()],
                    external_reference_ids: vec![],
                    supersedes_item_id: None,
                }],
                checkpoints: vec![],
            },
            initial_session: None,
            commit_id: "c-cap1".into(),
            idempotency_key: "idem-cap1".into(),
        },
    )
    .unwrap();

    let mut mind = LivingMindFacade::new(&mut db);

    // Scenario G: Failed experience preserved honestly linked to raw source
    let exp = mind
        .experience_record(
            &owner,
            &ExperienceInput {
                local_id: "exp-fail-1".into(),
                revision_id: "exp-fail-1-r1".into(),
                kind: ExperienceKind::ToolInvocation,
                title: "Manifest check attempt #1".into(),
                action_id: Some("act-1".into()),
                tool: Some("verify_manifest".into()),
                outcome_class: ExperienceOutcomeClass::Failed,
                outcome_summary: "SHA mismatch on line 4".into(),
                failure_or_warning_note: Some("preserve failure record".into()),
                raw_trace_refs: vec![src.clone()],
                task_ref: None,
                related_refs: vec![],
                access_tier: AccessTier::DomainShared,
                metadata_tags: vec!["negative_experience".into()],
            },
            "exp-1",
        )
        .unwrap();
    assert_eq!(exp.payload.outcome_class, ExperienceOutcomeClass::Failed);

    // Scenario H: Long-horizon task lifecycle with dependency, blocker, checkpoint, suspend, stale dep resume & cancel
    mind.task_create(
        &owner,
        &TaskCreateInput {
            local_id: "task-alpha".into(),
            revision_id: "t1".into(),
            title: "Ship Living Mind".into(),
            objective: "Pass A..K".into(),
            project_id: Some("proj-alpha".into()),
            due_coordinate: None,
            access_tier: AccessTier::DomainShared,
            dependencies: vec![TaskDependencySpec {
                target_ref: src.clone(),
                role: DependencyRole::Required,
                pin_mode: PinMode::ImmutableRevision,
            }],
        },
        "tk1",
    )
    .unwrap();
    mind.task_activate(&owner, "task-alpha", "t2", "tk2").unwrap();
    mind.task_register_blocker(
        &owner,
        "task-alpha",
        "t3",
        TaskBlocker {
            blocker_id: "blk-1".into(),
            reason: "awaiting spec-1 audit".into(),
            target_ref: Some(src.clone()),
            resolved: false,
            resolution_note: None,
        },
        "tk3",
    )
    .unwrap();
    // Completing while blocked must fail!
    assert!(matches!(
        mind.task_complete(&owner, "task-alpha", "t4-bad", vec![], "tk4b"),
        Err(MindError::StaleConflict(_))
    ));
    // Checkpoint resolves blocker, then suspend -> withdraw spec-1 -> task_resume warns!
    mind.task_checkpoint(
        &owner,
        "task-alpha",
        "t4",
        TaskCheckpoint {
            checkpoint_id: "cp-1".into(),
            summary: "audit finished".into(),
            cursor: Some("step-2".into()),
            updated_unix_ms: 500,
        },
        &["blk-1".into()],
        "tk4",
    )
    .unwrap();
    mind.task_suspend(&owner, "task-alpha", "t5", Some("handover"), "tk5").unwrap();

    // Create a view and mark it stale so Lifeboat sees active task + stale view warning
    mind.view_create(
        &owner,
        &ViewDefinition {
            view_local_id: "view-alpha".into(),
            title: "Alpha View".into(),
            template: ViewDomainTemplate::LifeboatProjectView {
                project_id: "proj-alpha".into(),
            },
            audience_access_tier: AccessTier::DomainShared,
            families: vec![Family::Source],
            max_items: 8,
            include_supporting_evidence: false,
        },
        "va1",
    )
    .unwrap();
    mind.db
        .mark_maintained_state(&owner, "research", "research::view-alpha", MaintenanceState::Stale, Some("spec changed"))
        .unwrap();

    // Scenario I: Lifeboat continuity recruitment preserves persona & surfaces task + stale view warnings!
    let life = mind
        .lifeboat_recruit_continuity(
            &owner,
            &CapsuleResumeRequest {
                capsule: cap_ref,
                max_bytes: None,
                expand_item_ids: vec![],
                expand_references: false,
                reference_excerpt_bytes: 0,
            },
        )
        .unwrap();
    assert!(life.persona_preserved);
    assert!(!life.resume_package.model_instance_continuity_asserted);
    assert_eq!(life.resume_package.persona_profile.agent_role, "Living Mind Architect");
    assert_eq!(life.active_tasks.len(), 1);
    assert_eq!(life.stale_views.len(), 1);

    // Move spec-1 to r2 -> task_resume flags stale dependency
    publish_source_doc(mind.db, &owner, "spec-1", "r2", Some("r1"), AccessTier::DomainShared, Lifecycle::Proposed, "Revised spec.");
    let res_rep = mind.task_resume(&owner, "task-alpha", "t6", "tk6").unwrap();
    assert!(!res_rep.can_proceed);
    assert!(!res_rep.stale_dependencies.is_empty());
    // Cancel requires explicit reason, and preserves complete revision history
    assert!(mind.task_cancel(&owner, "task-alpha", "t7-err", "   ", "tk7e").is_err());
    let (_, cancelled) = mind.task_cancel(&owner, "task-alpha", "t7", "superseded by v2 spec", "tk7").unwrap();
    assert_eq!(cancelled.status, TaskStatus::Cancelled);
    let hist = mind.task_history(&owner, "task-alpha").unwrap();
    assert_eq!(hist.len(), 7);

    // Scenario J: Maintenance job enqueue, bounded tick, simulated crash -> UncertainSideEffect, recovery!
    mind.maintenance_enqueue(
        &owner,
        "job-1",
        &MaintenanceOperationKind::SourceIngestionReconcile {
            scope_tag: "proj-alpha".into(),
        },
        None,
        100,
        "mj-1",
    )
    .unwrap();
    mind.maintenance_enqueue(
        &owner,
        "job-2",
        &MaintenanceOperationKind::ViewRefresh {
            view_local_id: "view-alpha".into(),
            expected_prior_rev: None,
        },
        None,
        200,
        "mj-2",
    )
    .unwrap();

    // Tick 1: simulate crash before commit on job-1 -> surfaces UncertainSideEffect; skips job-2 under max_jobs=1
    let tick1 = mind
        .maintenance_tick(
            &owner,
            &MaintenanceTickOptions {
                max_jobs: 1,
                expected_watermark_unix_ms: Some(0),
                simulate_crash_before_commit_job_id: Some("job-1".into()),
            },
        )
        .unwrap();
    assert_eq!(tick1.uncertain_side_effects, 1);
    assert_eq!(tick1.skipped_budget, 1);
    assert_eq!(
        mind.maintenance_list(&owner, Some(MaintenanceJobStatus::UncertainSideEffect)).unwrap().len(),
        1
    );

    // Recover job-1 -> requeue idempotent & finish both cleanly with advancing watermark!
    mind.maintenance_recover_uncertain(&owner, "job-1", true).unwrap();
    let tick2 = mind
        .maintenance_tick(
            &owner,
            &MaintenanceTickOptions {
                max_jobs: 10,
                expected_watermark_unix_ms: None,
                simulate_crash_before_commit_job_id: None,
            },
        )
        .unwrap();
    assert_eq!(tick2.completed, 2);
    assert_eq!(tick2.new_watermark_unix_ms, 200);
}
