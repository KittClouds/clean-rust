use std::io::{BufRead, BufReader};
use std::path::Path;
use std::process::{Child, Command, Stdio};
use std::time::Duration;

use orraea_foundation::{
    AccessTier, CapsuleCreateRequest, CapsuleDocument, CapsuleRetentionPolicy,
    ContinuityEpistemicStatus, ContinuityItem, ContinuityItemCategory, Database, DatabaseContinuityExt,
    DatabaseError, DatabaseMemoryExt, DatabaseRepresentationExt, DomainDefinition, DomainKind,
    EpistemicKind, EvidenceKind, ExecutionState, Family, FamilyData, IsolationMode, Lifecycle,
    MemberRole, MembershipChange, MemoryRelationInput, NarrativeKind, PersonaProfile, PrincipalKind,
    RecordEnvelope, RecordKey, RecordMutation, RecordRef, RepresentationGeneration,
    RepresentationKind, RepresentationStatus, RequestActor, RetentionClass, ScientificKind,
    SourceKind, TemporalAxis, TemporalCoordinate, TemporalPrecision, TypedChangeSet,
};
use orraea_recall::{
    AccessPolicy, AcquisitionObligation, AcquisitionOrgan, ContextEnvironment, OrganExecutionStatus,
    OutputBudget, OutputProfile, PlugConfig, PlugConnection, RecallCompleteness, RecallError,
    RecallRequest, build_domain_representations, execute_recall,
};
use tempfile::TempDir;

fn open_db() -> (TempDir, Database) {
    let dir = TempDir::new().unwrap();
    let db = Database::open(dir.path().join("orraea.sqlite")).unwrap();
    (dir, db)
}

fn actor(domain: &str, principal: &str) -> RequestActor {
    RequestActor {
        principal_id: principal.into(),
        domain_id: domain.into(),
    }
}

fn setup_domain(db: &mut Database, domain: &str, kind: DomainKind, owner: &str) {
    db.create_domain(&DomainDefinition {
        domain_id: domain.into(),
        kind,
        display_name: domain.into(),
        isolation: IsolationMode::SharedDatabase,
        policy_version: 1,
        owner_principal_id: owner.into(),
        owner_kind: PrincipalKind::Human,
        idempotency_key: format!("create-{domain}"),
        commit_id: format!("commit-{domain}"),
    })
    .unwrap();
}

#[allow(clippy::too_many_arguments)]
fn set_member(
    db: &mut Database,
    owner: &RequestActor,
    domain: &str,
    principal: &str,
    role: MemberRole,
    scopes: Vec<&str>,
    active: bool,
    tag: &str,
) {
    db.change_membership(
        owner,
        &MembershipChange {
            event_id: format!("ev-{tag}"),
            domain_id: domain.into(),
            principal_id: principal.into(),
            principal_kind: PrincipalKind::Human,
            role,
            scopes: scopes.into_iter().map(str::to_owned).collect(),
            active,
            idempotency_key: format!("idem-{tag}"),
            commit_id: format!("commit-{tag}"),
        },
    )
    .unwrap();
}

#[allow(clippy::too_many_arguments)]
fn text_record(
    domain: &str,
    local: &str,
    rev: &str,
    expected: Option<&str>,
    tier: AccessTier,
    owner: &str,
    title: &str,
    body: &str,
    data: FamilyData,
) -> RecordMutation {
    RecordMutation {
        key: RecordKey::new(domain, local),
        revision_id: rev.into(),
        expected_current_revision_id: expected.map(str::to_owned),
        format_id: "text/utf-8".into(),
        schema_id: "orraea/text-v1".into(),
        payload: body.as_bytes().to_vec(),
        envelope: RecordEnvelope {
            schema_version: 1,
            lifecycle: Lifecycle::Proposed,
            access_tier: tier,
            owner_principal_id: owner.into(),
            branch_id: None,
            title: title.into(),
            family_data: data,
            authority_evidence: None,
            authority_rationale: None,
        },
        source_bindings: vec![],
        temporal_coordinates: vec![],
    }
}

fn source_data(name: &str) -> FamilyData {
    FamilyData::Source {
        kind: SourceKind::Document,
        media_type: "text/plain".into(),
        external_key: Some(name.into()),
        source_uri: None,
        source_digest: None,
        parent: None,
    }
}

fn change(id: &str, records: Vec<RecordMutation>, relations: Vec<MemoryRelationInput>) -> TypedChangeSet {
    TypedChangeSet {
        commit_id: format!("commit-{id}"),
        idempotency_key: format!("idem-{id}"),
        records,
        relations,
        cross_domain_grants: vec![],
        external_references: vec![],
        legacy_mappings: vec![],
    }
}

#[test]
fn pre_candidate_acl_never_leaks_and_live_revocation_takes_effect_immediately() {
    let (_dir, mut db) = open_db();
    setup_domain(&mut db, "lib", DomainKind::ScientificLibrary, "alice");
    let alice = actor("lib", "alice");
    let bob = actor("lib", "bob");
    let cathy = actor("lib", "cathy");
    set_member(&mut db, &alice, "lib", "bob", MemberRole::Reader, vec!["library:read"], true, "add-bob");
    set_member(&mut db, &alice, "lib", "cathy", MemberRole::Custodian, vec!["library:read", "library:write"], true, "add-cathy");

    db.publish(
        &alice,
        &change(
            "seed-acl",
            vec![
                text_record(
                    "lib",
                    "pub-doc",
                    "pub-r1",
                    None,
                    AccessTier::DomainShared,
                    "alice",
                    "Public Hyperion Architecture",
                    "Hyperion stabilizer calibration verified for public release.",
                    source_data("pub"),
                ),
                text_record(
                    "lib",
                    "priv-doc",
                    "priv-r1",
                    None,
                    AccessTier::Private,
                    "alice",
                    "Private Hyperion Notes",
                    "Hyperion private secret parameter alpha=42.",
                    source_data("priv"),
                ),
            ],
            vec![],
        ),
    )
    .unwrap();
    db.publish(
        &cathy,
        &change(
            "seed-sealed",
            vec![text_record(
                "lib",
                "sealed-doc",
                "sealed-r1",
                None,
                AccessTier::Sealed,
                "cathy",
                "Sealed Hyperion Holdout",
                "Hyperion sealed holdout confidential key.",
                source_data("sealed"),
            )],
            vec![],
        ),
    )
    .unwrap();

    build_domain_representations(&mut db, &alice, "acl-gen", None, false).unwrap();

    // Owner sees Private, Reader (`bob`) ONLY sees DomainShared (zero leak even in stage metrics).
    let req = RecallRequest::simple("lib", "Hyperion");
    let alice_pkt = execute_recall(&db, &alice, &req, None, None).unwrap();
    let bob_pkt = execute_recall(&db, &bob, &req, None, None).unwrap();

    let alice_ids: Vec<&str> = alice_pkt
        .ranked_candidates
        .iter()
        .map(|c| c.key.local_id.as_str())
        .collect();
    let bob_ids: Vec<&str> = bob_pkt
        .ranked_candidates
        .iter()
        .map(|c| c.key.local_id.as_str())
        .collect();

    assert!(alice_ids.contains(&"pub-doc"));
    assert!(alice_ids.contains(&"priv-doc"));
    assert!(!alice_ids.contains(&"sealed-doc"));
    assert_eq!(bob_ids, vec!["pub-doc"]);
    assert_eq!(bob_pkt.context_blocks.len(), 1);
    assert_eq!(bob_pkt.context_blocks[0].key.local_id, "pub-doc");
    assert_eq!(bob_pkt.stage_metrics.discovered, bob_pkt.stage_metrics.exposed_after_eligibility);

    // Live revocation removes bob's access immediately.
    set_member(&mut db, &alice, "lib", "bob", MemberRole::Reader, vec![], false, "revoke-bob");
    let revoked_err = execute_recall(&db, &bob, &req, None, None).unwrap_err();
    assert!(matches!(
        revoked_err,
        RecallError::Foundation(DatabaseError::PermissionDenied(_))
    ));

    // Domain mismatch is rejected upfront.
    let cross = actor("other", "alice");
    let mismatch_err = execute_recall(&db, &cross, &req, None, None).unwrap_err();
    assert!(matches!(
        mismatch_err,
        RecallError::Foundation(DatabaseError::PermissionDenied(_))
    ));
}

#[test]
fn stale_and_failed_representations_preserve_prior_active_and_fallback_recovers_unindexed() {
    let (_dir, mut db) = open_db();
    setup_domain(&mut db, "lib", DomainKind::ScientificLibrary, "alice");
    let alice = actor("lib", "alice");

    db.publish(
        &alice,
        &change(
            "d1",
            vec![text_record(
                "lib",
                "doc-1",
                "doc1-r1",
                None,
                AccessTier::DomainShared,
                "alice",
                "Baseline Gyroscope",
                "Gyroscope resonance stability measurement pass.",
                source_data("doc-1"),
            )],
            vec![],
        ),
    )
    .unwrap();
    let stats = build_domain_representations(&mut db, &alice, "g1", None, false).unwrap();
    let lex_g1 = stats.lexical_generation_id;

    // Publish doc-2 AFTER gen-1 so it is unindexed in g1, plus record a FAILED generation g2.
    db.publish(
        &alice,
        &change(
            "d2",
            vec![text_record(
                "lib",
                "doc-2",
                "doc2-r1",
                None,
                AccessTier::DomainShared,
                "alice",
                "Post-Index Magnetometer",
                "Magnetometer quantum flutter anomaly discovered after g1.",
                source_data("doc-2"),
            )],
            vec![],
        ),
    )
    .unwrap();
    let failed_gen = RepresentationGeneration {
        generation_id: "lex-g2-failed".into(),
        domain_id: "lib".into(),
        kind: RepresentationKind::LexicalContext,
        status: RepresentationStatus::Failed,
        producer_id: "orraea-contextual-lexical/v1".into(),
        configuration_digest: "deadbeef".into(),
        model_identity_json: "{}".into(),
        source_count: 0,
        entry_count: 0,
        byte_size: 0,
        failure_reason: Some("simulated interrupted rebuild".into()),
        created_commit_id: "commit-failed-gen".into(),
        last_verified_unix_ms: 1_700_000_001_000,
    };
    db.publish_contextual_generation(&alice, &failed_gen, &[], false)
        .unwrap();

    // g1 remains Active despite g2 failing; doc-1 hits g1.
    let gens = db
        .list_representation_generations(&alice, "lib", Some(RepresentationKind::LexicalContext))
        .unwrap();
    assert!(gens.iter().any(|g| g.generation_id == lex_g1 && g.status == RepresentationStatus::Active));
    assert!(gens.iter().any(|g| g.generation_id == "lex-g2-failed" && g.status == RepresentationStatus::Failed));

    // Unindexed doc-2 is recovered seamlessly by RawSourceFallback.
    let mut req = RecallRequest::simple("lib", "Magnetometer quantum flutter");
    req.budgets.enable_numerical = false;
    let pkt = execute_recall(&db, &alice, &req, None, None).unwrap();
    assert!(pkt.ranked_candidates.iter().any(|c| c.key.local_id == "doc-2"));
    assert!(pkt.acquisition_trace.iter().any(|t| t.status == OrganExecutionStatus::FallbackRaw));

    // Mark g1 as Stale -> query uses Stale generation + reports PartialStaleFallback honestly.
    db.mark_representation_status(
        &alice,
        "lib",
        &lex_g1,
        RepresentationStatus::Stale,
        Some("manual stale check"),
    )
    .unwrap();
    let mut req_gyro = RecallRequest::simple("lib", "Gyroscope resonance");
    req_gyro.budgets.enable_numerical = false;
    let pkt_stale = execute_recall(&db, &alice, &req_gyro, None, None).unwrap();
    assert!(pkt_stale.ranked_candidates.iter().any(|c| c.key.local_id == "doc-1"));
    assert_eq!(pkt_stale.completeness, RecallCompleteness::PartialStaleFallback);
}

#[test]
fn historical_vs_current_and_relative_temporal_resolution() {
    let (_dir, mut db) = open_db();
    setup_domain(&mut db, "mem", DomainKind::AgentMemory, "alice");
    let alice = actor("mem", "alice");

    let t_old = 1_732_000_000_000i64; // ~2024-11-19
    let t_new = t_old + 2 * 86_400_000; // +2 days

    let mut m1 = text_record(
        "mem",
        "bike",
        "r1",
        None,
        AccessTier::DomainShared,
        "alice",
        "Primary Bike Preference",
        "User prefers vintage cobalt gravel bicycle.",
        source_data("bike"),
    );
    m1.temporal_coordinates.push(TemporalCoordinate {
        coordinate_id: "tc1".into(),
        axis: TemporalAxis::EventValid,
        calendar_id: "gregorian".into(),
        precision: TemporalPrecision::Day,
        lower_bound: Some(t_old),
        upper_bound: Some(t_old + 86_399_999),
        value_label: Some("2024-11-19".into()),
        unknown_reason: None,
        branch_id: None,
        disclosure_ordinal: None,
    });
    db.publish(&alice, &change("b1", vec![m1], vec![])).unwrap();

    let mut m2 = text_record(
        "mem",
        "bike",
        "r2",
        Some("r1"),
        AccessTier::DomainShared,
        "alice",
        "Updated Bike Preference",
        "User upgraded to titanium road bicycle today.",
        source_data("bike"),
    );
    m2.temporal_coordinates.push(TemporalCoordinate {
        coordinate_id: "tc2".into(),
        axis: TemporalAxis::EventValid,
        calendar_id: "gregorian".into(),
        precision: TemporalPrecision::Day,
        lower_bound: Some(t_new),
        upper_bound: Some(t_new + 86_399_999),
        value_label: Some("2024-11-21".into()),
        unknown_reason: None,
        branch_id: None,
        disclosure_ordinal: None,
    });
    db.publish(&alice, &change("b2", vec![m2], vec![])).unwrap();

    build_domain_representations(&mut db, &alice, "tgen", None, false).unwrap();

    // CurrentOnly never leaks superseded r1 even when explicitly searching for cobalt gravel.
    let mut req_cur = RecallRequest::simple("mem", "cobalt gravel bicycle");
    req_cur.budgets.enable_numerical = false;
    req_cur.access_policy = AccessPolicy::CurrentOnly;
    let cur_pkt = execute_recall(&db, &alice, &req_cur, None, None).unwrap();
    assert!(!cur_pkt.ranked_candidates.iter().any(|c| c.revision_id == "r1"));

    // AllowHistorical recovers r1 with is_current == false!
    let mut req_hist = req_cur.clone();
    req_hist.access_policy = AccessPolicy::AllowHistorical;
    let hist_pkt = execute_recall(&db, &alice, &req_hist, None, None).unwrap();
    let r1 = hist_pkt
        .ranked_candidates
        .iter()
        .find(|c| c.revision_id == "r1")
        .expect("historical r1 must be recovered");
    assert!(!r1.is_current);

    // Relative time "yesterday" resolves against reference_time_unix_ms = t_new + 1 day -> matches t_new!
    let mut req_rel = RecallRequest::simple("mem", "what bicycle update happened yesterday");
    req_rel.budgets.enable_numerical = false;
    req_rel.temporal.reference_time_unix_ms = Some(t_new + 86_400_000 + 3_600_000);
    let rel_pkt = execute_recall(&db, &alice, &req_rel, None, None).unwrap();
    let pq = rel_pkt.prepared_query.as_ref().unwrap();
    assert!(pq.parsed_date_bounds.is_some());
    assert!(rel_pkt.ranked_candidates.iter().any(|c| c.key.local_id == "bike" && c.revision_id == "r2"));
}

#[test]
fn compound_obligations_rrf_dedup_and_identical_content_attempts_stay_distinct() {
    let (_dir, mut db) = open_db();
    setup_domain(&mut db, "lab", DomainKind::ScientificLibrary, "alice");
    let alice = actor("lab", "alice");

    let shared_payload = "identical failure trace on port 9090 during cold handshake";
    let a1 = text_record(
        "lab",
        "attempt-01",
        "att1-r1",
        None,
        AccessTier::DomainShared,
        "alice",
        "Run Attempt 01",
        shared_payload,
        FamilyData::Scientific {
            kind: ScientificKind::Attempt,
            canonical_key: Some("run:01".into()),
            program_id: None,
            campaign_id: Some("c1".into()),
            experiment_id: Some("e1".into()),
            attempt_id: Some("01".into()),
            status: "failed".into(),
            source_manifest_digest: None,
            configuration_digest: None,
            result_digest: None,
            negative_reason: Some("timeout".into()),
        },
    );
    let a2 = text_record(
        "lab",
        "attempt-02",
        "att2-r1",
        None,
        AccessTier::DomainShared,
        "alice",
        "Run Attempt 02",
        shared_payload,
        FamilyData::Scientific {
            kind: ScientificKind::Attempt,
            canonical_key: Some("run:02".into()),
            program_id: None,
            campaign_id: Some("c1".into()),
            experiment_id: Some("e1".into()),
            attempt_id: Some("02".into()),
            status: "failed".into(),
            source_manifest_digest: None,
            configuration_digest: None,
            result_digest: None,
            negative_reason: Some("timeout".into()),
        },
    );
    let ev1 = text_record(
        "lab",
        "ev-01",
        "ev1-r1",
        None,
        AccessTier::DomainShared,
        "alice",
        "Evidence Binding for Attempt 01",
        "Wire trace confirms port 9090 handshake timeout in attempt 01.",
        FamilyData::Evidential {
            kind: EvidenceKind::EvidenceBinding,
            evidence: RecordRef {
                key: RecordKey::new("lab", "attempt-01"),
                revision_id: "att1-r1".into(),
            },
            proposition: None,
            role: "primary_trace".into(),
            rationale: "port 9090 log".into(),
        },
    );
    let rel = MemoryRelationInput {
        relation_id: "rel-ev1".into(),
        relation_kind: "evidenced_by".into(),
        from: RecordRef {
            key: RecordKey::new("lab", "attempt-01"),
            revision_id: "att1-r1".into(),
        },
        to: RecordRef {
            key: RecordKey::new("lab", "ev-01"),
            revision_id: "ev1-r1".into(),
        },
        rationale: "attempt-01 linked to ev-01".into(),
    };
    db.publish(&alice, &change("sci", vec![a1, a2, ev1], vec![rel]))
        .unwrap();
    build_domain_representations(&mut db, &alice, "scigen", None, false).unwrap();

    let mut req = RecallRequest::simple("lab", "port 9090 handshake timeout");
    req.budgets.enable_numerical = false;
    req.obligations = vec![AcquisitionObligation {
        obligation_id: "sci-and-ev".into(),
        description: "Find failure attempts and supporting evidence".into(),
        required_families: vec![Family::Scientific, Family::Evidential],
        required_identities: vec![],
        require_temporal: false,
        min_witnesses: 3,
    }];

    let pkt = execute_recall(&db, &alice, &req, None, None).unwrap();
    let local_ids: Vec<&str> = pkt
        .ranked_candidates
        .iter()
        .map(|c| c.key.local_id.as_str())
        .collect();
    assert!(local_ids.contains(&"attempt-01"));
    assert!(local_ids.contains(&"attempt-02"));
    assert!(local_ids.contains(&"ev-01"));
    assert_eq!(pkt.obligations.len(), 1);
    assert!(pkt.obligations[0].satisfied);
    assert!(pkt.obligations[0].witness_count >= 3);
}

#[test]
fn foxglove_perspective_layers_and_lifeboat_resume_integration() {
    let (_dir, mut db) = open_db();
    setup_domain(&mut db, "fox", DomainKind::Foxglove, "author");
    let author = actor("fox", "author");

    let mut ch1 = text_record(
        "fox",
        "scene-ch1",
        "fox-ch1-r1",
        None,
        AccessTier::DomainShared,
        "author",
        "Chapter 1 Harbor Meeting",
        "Alice saw the lantern flicker at the northern pier.",
        FamilyData::Narrative {
            kind: NarrativeKind::Scene,
            world_id: "w1".into(),
            branch_id: "canon".into(),
            epistemic_layer: "character_belief".into(),
            holder_id: Some("pov_alice".into()),
            disclosure_chapter: Some(1),
            story_coordinate: Some("ch1".into()),
            alternate_of: None,
        },
    );
    ch1.temporal_coordinates.push(TemporalCoordinate {
        coordinate_id: "tc-ch1".into(),
        axis: TemporalAxis::Disclosure,
        calendar_id: "story".into(),
        precision: TemporalPrecision::Ordinal,
        lower_bound: Some(1),
        upper_bound: Some(1),
        value_label: Some("ch1".into()),
        unknown_reason: None,
        branch_id: Some("canon".into()),
        disclosure_ordinal: Some(1),
    });

    let mut spoiler_ch3 = text_record(
        "fox",
        "truth-ch3",
        "fox-ch3-r1",
        None,
        AccessTier::DomainShared,
        "author",
        "Chapter 3 Hidden Betrayal",
        "The lantern was signaled by the harbor master in world truth chapter 3.",
        FamilyData::Epistemic {
            kind: EpistemicKind::Claim,
            proposition: "Harbor master betrayed Alice".into(),
            polarity: "asserted".into(),
            layer: "world_truth".into(),
            holder: None,
            confidence_millionths: Some(1_000_000),
            disclosure_ordinal: Some(3),
        },
    );
    spoiler_ch3.temporal_coordinates.push(TemporalCoordinate {
        coordinate_id: "tc-ch3".into(),
        axis: TemporalAxis::Disclosure,
        calendar_id: "story".into(),
        precision: TemporalPrecision::Ordinal,
        lower_bound: Some(3),
        upper_bound: Some(3),
        value_label: Some("ch3".into()),
        unknown_reason: None,
        branch_id: Some("canon".into()),
        disclosure_ordinal: Some(3),
    });
    spoiler_ch3.envelope.branch_id = Some("canon".into());
    ch1.envelope.branch_id = Some("canon".into());

    db.publish(&author, &change("fox-seed", vec![ch1, spoiler_ch3], vec![]))
        .unwrap();
    build_domain_representations(&mut db, &author, "foxgen", None, false).unwrap();

    let mut req_fox = RecallRequest::simple("fox", "lantern northern pier harbor");
    req_fox.profile = OutputProfile::FoxglovePerspective;
    req_fox.branch_id = Some("canon".into());
    req_fox.temporal.holder_id = Some("pov_alice".into());
    req_fox.temporal.max_disclosure_ordinal = Some(2);
    req_fox.temporal.include_world_truth = false;
    req_fox.budgets.enable_numerical = false;

    let fox_pkt = execute_recall(&db, &author, &req_fox, None, None).unwrap();
    let fox_ids: Vec<&str> = fox_pkt
        .ranked_candidates
        .iter()
        .map(|c| c.key.local_id.as_str())
        .collect();
    assert!(fox_ids.contains(&"scene-ch1"));
    assert!(!fox_ids.contains(&"truth-ch3"), "world_truth ch3 must not leak into ch2 pov_alice!");

    // Lifeboat Resume integration
    setup_domain(&mut db, "agent", DomainKind::AgentMemory, "curator");
    let curator = actor("agent", "curator");
    let cap_key = RecordKey::new("agent", "cap-1");
    let doc = CapsuleDocument {
        schema_version: 1,
        capsule_id: "cap-1".into(),
        project_id: "proj-a".into(),
        curator_principal_id: "curator".into(),
        collaborator_principals: vec![],
        status: orraea_foundation::CapsuleStatus::Active,
        archive_rationale: None,
        persona_profile: PersonaProfile {
            communication_style: "rigorous".into(),
            intellectual_dispositions: vec!["cite evidence".into()],
            agent_role: "Memory Engineer".into(),
            responsibilities: vec!["build recall".into()],
            working_identity: "Ada".into(),
        },
        project_orientation: "ORRÆA Block II".into(),
        execution_state: ExecutionState {
            current_focus: "Integrating Lifeboat with Recall".into(),
            active_branch: Some("main".into()),
            open_questions: vec![],
            next_actions: vec!["Verify resume packet".into()],
            latest_checkpoint_id: None,
        },
        attached_sessions: vec![],
        forked_from: None,
        merged_from: vec![],
        retention_policy: CapsuleRetentionPolicy::default(),
        items: vec![ContinuityItem {
            item_id: "ci-1".into(),
            category: ContinuityItemCategory::Decision,
            epistemic_status: ContinuityEpistemicStatus::ObservedFact,
            retention_class: RetentionClass::Core,
            summary: "RRF fusion parameter k defaults to 60".into(),
            detail: None,
            rationale: None,
            protected: true,
            retired: false,
            retirement_rationale: None,
            inherited_from: None,
            references: vec![],
            external_reference_ids: vec![],
            supersedes_item_id: None,
        }],
        checkpoints: vec![],
    };
    db.capsule_create(
        &curator,
        &CapsuleCreateRequest {
            key: cap_key.clone(),
            revision_id: "cap1-r1".into(),
            title: "Ada Continuity Capsule".into(),
            access_tier: AccessTier::DomainShared,
            document: doc,
            initial_session: None,
            idempotency_key: "idem-cap".into(),
            commit_id: "commit-cap".into(),
        },
    )
    .unwrap();
    let mut cap_req = RecallRequest::simple("agent", "RRF fusion k");
    cap_req.budgets.enable_numerical = false;
    cap_req.profile = OutputProfile::LifeboatResume {
        capsule: RecordRef {
            key: cap_key,
            revision_id: "cap1-r1".into(),
        },
    };
    let cap_pkt = execute_recall(&db, &curator, &cap_req, None, None).unwrap();
    assert!(cap_pkt.capsule_resume.is_some());
    assert!(cap_pkt
        .ranked_candidates
        .iter()
        .any(|c| c.organ == AcquisitionOrgan::LifeboatCapsule));
}

#[test]
fn context_weaver_budget_pagination_and_programmable_environment() {
    let (_dir, mut db) = open_db();
    setup_domain(&mut db, "env", DomainKind::ScientificLibrary, "alice");
    let alice = actor("env", "alice");

    let mut recs = Vec::new();
    for i in 1..=5 {
        let r = text_record(
            "env",
            &format!("doc-{i}"),
            &format!("env-d{i}-r1"),
            None,
            AccessTier::DomainShared,
            "alice",
            &format!("Telemetry Packet {i}"),
            &format!("Orbital telemetry station {i} recorded aurora flux nominal parameters."),
            source_data(&format!("doc-{i}")),
        );
        recs.push(r);
    }
    db.publish(&alice, &change("env-seed", recs, vec![])).unwrap();
    db.publish(
        &alice,
        &change(
            "env-r2",
            vec![text_record(
                "env",
                "doc-1",
                "env-d1-r2",
                Some("env-d1-r1"),
                AccessTier::DomainShared,
                "alice",
                "Telemetry Packet 1 v2",
                "Orbital telemetry station 1 upgraded aurora flux nominal parameters with dual antenna.",
                source_data("doc-1"),
            )],
            vec![],
        ),
    )
    .unwrap();
    build_domain_representations(&mut db, &alice, "envgen", None, false).unwrap();

    let ctx_env = ContextEnvironment::new(&db, &alice, "env", None);
    let mut req = RecallRequest::simple("env", "orbital telemetry aurora flux");
    req.budgets.enable_numerical = false;
    req.output_budget = OutputBudget {
        max_items: 2,
        max_bytes: 4096,
        max_estimated_tokens: None,
        per_source_limit: 2,
        per_family_limit: None,
    };

    let page1 = ctx_env.search(req.clone(), None).unwrap();
    assert_eq!(page1.context_blocks.len(), 2);
    assert_eq!(page1.completeness, RecallCompleteness::PartialBudgetExhausted);
    let cont = page1.continuation.clone().expect("continuation token expected");

    let page2 = ctx_env.continue_search(req, cont, None).unwrap();
    assert!(!page2.context_blocks.is_empty());
    let p1_ids: Vec<&str> = page1.context_blocks.iter().map(|b| b.key.local_id.as_str()).collect();
    let p2_ids: Vec<&str> = page2.context_blocks.iter().map(|b| b.key.local_id.as_str()).collect();
    for id in &p2_ids {
        assert!(!p1_ids.contains(id), "page 2 should not repeat page 1 item {id}");
    }

    let r1_ref = RecordRef {
        key: RecordKey::new("env", "doc-1"),
        revision_id: "env-d1-r1".into(),
    };
    let r2_ref = RecordRef {
        key: RecordKey::new("env", "doc-1"),
        revision_id: "env-d1-r2".into(),
    };
    let slice = ctx_env.slice_utf8(&r2_ref, 0, 17).unwrap();
    assert_eq!(slice, "Orbital telemetry");
    let insp = ctx_env.inspect_record(&r2_ref).unwrap();
    assert!(insp.is_current);
    let cmp = ctx_env.compare_revisions(&r1_ref, &r2_ref).unwrap();
    assert!(cmp.2, "payload digest changed between r1 and r2");
}

struct ChildGuard(Child);
impl Drop for ChildGuard {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

#[test]
fn live_plug_gpu_or_cpu_numerical_acquisition_and_graceful_unavailable_fallback() {
    let exe = Path::new(r"C:\ma-reality-vi-20261210\release\phoenix-embedd.exe");
    let model = Path::new(r"D:\phoenix-models\jina-embeddings-v5-text-nano-retrieval");
    let ort = Path::new(
        r"D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\ort130-gpu-nuget\extracted\runtimes\win-x64\native\onnxruntime.dll",
    );
    if !exe.exists() || !model.exists() || !ort.exists() {
        // Test graceful Unavailable path unconditionally even if external runtime paths are absent.
        let (_dir, mut db) = open_db();
        setup_domain(&mut db, "num", DomainKind::ScientificLibrary, "alice");
        let alice = actor("num", "alice");
        db.publish(
            &alice,
            &change(
                "n0",
                vec![text_record(
                    "num",
                    "d0",
                    "r1",
                    None,
                    AccessTier::DomainShared,
                    "alice",
                    "Orbital Dock",
                    "Vessel docked cleanly at berth four.",
                    source_data("d0"),
                )],
                vec![],
            ),
        )
        .unwrap();
        let req = RecallRequest::simple("num", "Vessel docked");
        let pkt = execute_recall(&db, &alice, &req, None, None).unwrap();
        assert_eq!(pkt.completeness, RecallCompleteness::PartialOrganUnavailable);
        return;
    }

    let pipe_name = format!("orraea-recall-test-{}", std::process::id());
    let mut child = Command::new(exe)
        .args([
            "--model-root",
            model.to_str().unwrap(),
            "--ort-dylib",
            ort.to_str().unwrap(),
            "--dim",
            "768",
            "--ep",
            "cpu",
            "--pipe-name",
            &pipe_name,
            "--warm",
        ])
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("spawn phoenix-embedd");

    let stdout = child.stdout.take().unwrap();
    let _guard = ChildGuard(child);
    let mut reader = BufReader::new(stdout);
    let mut ready_line = String::new();
    reader.read_line(&mut ready_line).expect("read READY line");
    assert!(ready_line.contains("READY"), "expected READY, got {ready_line}");

    let mut plug = PlugConnection::connect(&PlugConfig {
        pipe_name,
        dimension: 768,
        connect_timeout: Duration::from_secs(5),
    })
    .expect("connect to live phoenix-embedd");

    let (_dir, mut db) = open_db();
    setup_domain(&mut db, "sem", DomainKind::ScientificLibrary, "alice");
    let alice = actor("sem", "alice");
    db.publish(
        &alice,
        &change(
            "sem-docs",
            vec![
                text_record(
                    "sem",
                    "pet-care",
                    "sem-pet-r1",
                    None,
                    AccessTier::DomainShared,
                    "alice",
                    "Feline Nutrition",
                    "The veterinarian prescribed a grain-free salmon diet for my tabby cat.",
                    source_data("pet-care"),
                ),
                text_record(
                    "sem",
                    "quantum-math",
                    "sem-math-r1",
                    None,
                    AccessTier::DomainShared,
                    "alice",
                    "Eigenvalue Bounds",
                    "Hermitian matrix eigenvectors remain orthogonal under unitary similarity transforms.",
                    source_data("quantum-math"),
                ),
            ],
            vec![],
        ),
    )
    .unwrap();

    let stats = build_domain_representations(&mut db, &alice, "sem-g1", Some(&mut plug), true).unwrap();
    assert!(stats.numerical_generation_id.is_some());
    assert!(stats.numerical_entries >= 2);

    // Pure paraphrase query sharing zero content keywords with "feline/tabby/salmon":
    let mut req = RecallRequest::simple("sem", "what food should the doctor give the house pet");
    req.budgets.enable_lexical = false;
    req.budgets.enable_graph = false;
    req.budgets.enable_temporal = false;
    let pkt = execute_recall(&db, &alice, &req, Some(&mut plug), None).unwrap();
    assert_eq!(pkt.ranked_candidates[0].key.local_id, "pet-care");
    assert_eq!(pkt.ranked_candidates[0].organ, AcquisitionOrgan::NumericalPlug);
    assert_eq!(pkt.completeness, RecallCompleteness::Complete);

    // Drop/kill daemon and verify deterministic recall still succeeds with PartialOrganUnavailable!
    drop(plug);
    drop(_guard);
    let mut fallback_req = RecallRequest::simple("sem", "tabby cat salmon");
    fallback_req.budgets.enable_numerical = true;
    let fb_pkt = execute_recall(&db, &alice, &fallback_req, None, None).unwrap();
    assert_eq!(fb_pkt.ranked_candidates[0].key.local_id, "pet-care");
    assert_eq!(fb_pkt.completeness, RecallCompleteness::PartialOrganUnavailable);
}

#[test]
fn weaver_compacts_whole_documents_preserving_rank_order_and_all_complementary_witnesses() {
    let (_dir, mut db) = open_db();
    setup_domain(&mut db, "weave", DomainKind::AgentMemory, "alice");
    let alice = actor("weave", "alice");

    // 4 large (~9.5 KiB) sessions; previously two whole-session blocks (~19 KiB / ~4700 tok)
    // would saturate the 4096-token budget and drop session 3 & 4 (or skip rank 2!).
    let mut recs = Vec::new();
    for s_idx in 1..=4 {
        let mut body = format!("[Session s{s_idx} | Topic: Observatory Calibration]\n\n");
        for turn in 1..=28 {
            if turn == 20 {
                body.push_str(&format!(
                    "user: Confirm mirror actuator telemetry reading on bank {s_idx} matches optical interferometer.\n\n"
                ));
            } else {
                body.push_str(&format!(
                    "assistant: Background housekeeping log line {turn} documenting ambient dome cooling fan duty cycles and power rail telemetry stability across nightly checks.\n\n"
                ));
            }
        }
        recs.push(text_record(
            "weave",
            &format!("sess-{s_idx}"),
            &format!("wv-s{s_idx}-r1"),
            None,
            AccessTier::DomainShared,
            "alice",
            &format!("Observatory Session {s_idx}"),
            &body,
            source_data(&format!("sess-{s_idx}")),
        ));
    }
    db.publish(&alice, &change("weave-seed", recs, vec![])).unwrap();
    build_domain_representations(&mut db, &alice, "wvgen", None, false).unwrap();

    let mut req = RecallRequest::simple("weave", "mirror actuator optical interferometer bank");
    req.budgets.enable_numerical = false;
    req.output_budget = OutputBudget {
        max_items: 5,
        max_bytes: 20_480,
        max_estimated_tokens: Some(4_096),
        per_source_limit: 2,
        per_family_limit: None,
    };

    let pkt = execute_recall(&db, &alice, &req, None, None).unwrap();
    assert_eq!(
        pkt.context_blocks.len(),
        4,
        "all 4 large complementary sessions must fit inside 4096 tokens via interval windowing"
    );
    assert!(
        pkt.estimated_tokens <= 4_096,
        "estimated tokens {} exceeded 4096",
        pkt.estimated_tokens
    );
    for b in &pkt.context_blocks {
        assert!(
            b.source_excerpt.contains("mirror actuator"),
            "windowed block for {} lost query match",
            b.key.local_id
        );
    }
}
