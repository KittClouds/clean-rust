use orraea_foundation::{
    AccessTier, CollaborativeKind, ComputationalKind, ContinuityKind, CustodialKind, Database,
    DatabaseError, DatabaseMemoryExt, DomainDefinition, DomainKind, EpistemicKind, EvidenceKind,
    ExperienceKind, Family, FamilyData, FunctionalKind, GovernanceKind, IdentityKind,
    IsolationMode, Lifecycle, MemberRole, MembershipChange, NarrativeKind, ObservationKind,
    OperationalKind, OrganizationalKind, PrincipalKind, RecordEnvelope, RecordKey, RecordMutation,
    RecordRef, RequestActor, ScientificKind, SourceBinding, SourceCoordinateKind, SourceKind,
    SpatialKind, TemporalAxis, TemporalCoordinate, TemporalKind, TemporalPrecision,
    TypedChangeSet,
};
use tempfile::TempDir;

fn db() -> (TempDir, Database) {
    let dir = TempDir::new().unwrap();
    let db = Database::open(dir.path().join("orraea.sqlite")).unwrap();
    (dir, db)
}

fn create_domain(db: &mut Database, id: &str, kind: DomainKind, owner: &str) {
    assert!(
        !db.create_domain(&DomainDefinition {
            domain_id: id.into(),
            kind,
            display_name: id.into(),
            isolation: IsolationMode::SharedDatabase,
            policy_version: 1,
            owner_principal_id: owner.into(),
            owner_kind: PrincipalKind::Human,
            idempotency_key: format!("create-{id}"),
            commit_id: format!("commit-{id}"),
        })
        .unwrap()
    );
}

fn actor(domain: &str, principal: &str) -> RequestActor {
    RequestActor {
        principal_id: principal.into(),
        domain_id: domain.into(),
    }
}

fn record(
    domain: &str,
    local: &str,
    revision: &str,
    expected: Option<&str>,
    data: FamilyData,
    payload: Vec<u8>,
) -> RecordMutation {
    RecordMutation {
        key: RecordKey::new(domain, local),
        revision_id: revision.into(),
        expected_current_revision_id: expected.map(str::to_owned),
        format_id: "application/octet-stream".into(),
        schema_id: "fixture/raw-v1".into(),
        payload,
        envelope: RecordEnvelope {
            schema_version: 1,
            lifecycle: Lifecycle::Proposed,
            access_tier: AccessTier::DomainShared,
            owner_principal_id: "owner".into(),
            branch_id: None,
            title: local.into(),
            family_data: data,
            authority_evidence: None,
            authority_rationale: None,
        },
        source_bindings: vec![],
        temporal_coordinates: vec![],
    }
}

fn change(id: &str, records: Vec<RecordMutation>) -> TypedChangeSet {
    TypedChangeSet {
        commit_id: format!("commit-{id}"),
        idempotency_key: format!("idem-{id}"),
        records,
        relations: vec![],
        cross_domain_grants: vec![],
        external_references: vec![],
        legacy_mappings: vec![],
    }
}

fn families() -> Vec<FamilyData> {
    let rr = RecordRef {
        key: RecordKey::new("lib", "x"),
        revision_id: "r1".into(),
    };
    vec![
        FamilyData::Governance {
            kind: GovernanceKind::Policy,
            subject_id: None,
            policy_id: Some("p1".into()),
            scope: Some("domain".into()),
            permissions: vec!["read".into()],
            rationale: "least privilege".into(),
        },
        FamilyData::Source {
            kind: SourceKind::Document,
            media_type: "text/utf-8".into(),
            external_key: Some("legacy-1".into()),
            source_uri: None,
            source_digest: None,
            parent: None,
        },
        FamilyData::Identity {
            kind: IdentityKind::Occurrence,
            canonical_label: "Café 🦊".into(),
            namespace: "fiction".into(),
            aliases: vec!["fox".into()],
            target: None,
            occurrence_id: Some("occ-1".into()),
        },
        FamilyData::Observation {
            kind: ObservationKind::Measurement,
            subject: None,
            witness: None,
            value: Some("32".into()),
            unit: Some("families".into()),
            measurement_method: Some("count".into()),
        },
        FamilyData::Epistemic {
            kind: EpistemicKind::Hypothesis,
            proposition: "p".into(),
            polarity: "positive".into(),
            layer: "proposed".into(),
            holder: None,
            confidence_millionths: Some(600_000),
            disclosure_ordinal: None,
        },
        FamilyData::Evidential {
            kind: EvidenceKind::EvidenceBinding,
            evidence: rr.clone(),
            proposition: None,
            role: "support".into(),
            rationale: "exact bytes".into(),
        },
        FamilyData::Temporal {
            kind: TemporalKind::Calendar,
            axis: "event_valid".into(),
            calendar_id: "gregorian".into(),
            precision: "day".into(),
            label: Some("2026-12-10".into()),
            unknown_reason: None,
            branch_id: None,
        },
        FamilyData::Experiential {
            kind: ExperienceKind::ToolInvocation,
            actor: "agent-1".into(),
            action_id: Some("call-1".into()),
            tool: Some("read".into()),
            outcome: Some("ok".into()),
            feedback: None,
        },
        FamilyData::Functional {
            kind: FunctionalKind::OperationContract,
            operation_id: "resolve".into(),
            implementation_id: "orraea-core".into(),
            version: "1".into(),
            input_contract: "RecordRef".into(),
            output_contract: "StoredRecord".into(),
            dependencies: vec![],
            authorization_policy: "domain-read".into(),
            resource_requirements: "bounded".into(),
        },
        FamilyData::Organizational {
            kind: OrganizationalKind::Collection,
            collection_id: Some("col-1".into()),
            title: "Research".into(),
            view_contract: None,
            members: vec![rr.clone()],
            maintained_by: Some("owner".into()),
        },
        FamilyData::Computational {
            kind: ComputationalKind::GraphGeneration,
            generation_id: "g1".into(),
            producer_id: "reality-vi".into(),
            configuration_digest: "abc".into(),
            population_revision: Some(rr.clone()),
            supported_operations: vec!["traverse".into()],
            input_revisions: vec![rr.clone()],
        },
        FamilyData::Operational {
            kind: OperationalKind::Checkpoint,
            job_id: "job-1".into(),
            state: "paused".into(),
            watermark: Some("w1".into()),
            checkpoint: Some(rr.clone()),
            receipt: None,
            cursor: Some("c1".into()),
        },
        FamilyData::Scientific {
            kind: ScientificKind::NegativeResult,
            canonical_key: Some("research:run:x".into()),
            program_id: Some("P".into()),
            campaign_id: None,
            experiment_id: None,
            attempt_id: None,
            status: "negative".into(),
            source_manifest_digest: Some("source".into()),
            configuration_digest: Some("config".into()),
            result_digest: None,
            negative_reason: Some("null result".into()),
        },
        FamilyData::Collaborative {
            kind: CollaborativeKind::Obligation,
            author_id: "owner".into(),
            target: Some(rr.clone()),
            review_state: Some("open".into()),
            checkpoint: Some("step-2".into()),
            obligation_state: Some("unresolved".into()),
            due_coordinate: None,
        },
        FamilyData::Narrative {
            kind: NarrativeKind::CharacterPerspective,
            world_id: "world".into(),
            branch_id: "main".into(),
            epistemic_layer: "reader_disclosed".into(),
            holder_id: Some("reader".into()),
            disclosure_chapter: Some(2),
            story_coordinate: None,
            alternate_of: None,
        },
        FamilyData::Spatial {
            kind: SpatialKind::Place,
            coordinate_system: "local".into(),
            geometry_format: Some("wkb".into()),
            geometry_bytes: vec![0, 255],
            parent_place: None,
            route_from: None,
            route_to: None,
        },
        FamilyData::Custodial {
            kind: CustodialKind::AuditRecord,
            target: Some(rr.clone()),
            actor_id: "custodian".into(),
            authority_reference: "receipt".into(),
            evidence_reference: Some(rr),
            effective_from: None,
            effective_until: None,
            revokes: None,
        },
        FamilyData::Continuity {
            kind: ContinuityKind::PersonaProfile,
            project_id: "proj-alpha".into(),
            capsule_id: "cap-alpha".into(),
            curator_principal_id: "owner".into(),
            session_id: Some("sess-1".into()),
            checkpoint_id: None,
            parent_capsule: None,
            status: "active".into(),
            summary: "concise engineering collaborator".into(),
        },
    ]
}

#[test]
fn all_eighteen_versioned_families_round_trip_without_identity_collapse() {
    let (_dir, mut db) = db();
    create_domain(&mut db, "lib", DomainKind::ScientificLibrary, "owner");
    let input = families();
    assert_eq!(input.len(), 18);
    assert_eq!(
        input
            .iter()
            .map(FamilyData::family)
            .collect::<std::collections::HashSet<_>>()
            .len(),
        18
    );
    let records = input
        .iter()
        .enumerate()
        .map(|(i, data)| {
            let mut r = record(
                "lib",
                &format!("r{i}"),
                &format!("v{i}"),
                None,
                data.clone(),
                vec![i as u8, 0, 255],
            );
            r.envelope.owner_principal_id = "owner".into();
            r
        })
        .collect();
    db.publish(&actor("lib", "owner"), &change("families", records))
        .unwrap();
    for (i, expected) in input.iter().enumerate() {
        let found = db
            .read_current(
                &actor("lib", "owner"),
                &RecordKey::new("lib", format!("r{i}")),
            )
            .unwrap();
        assert_eq!(&found.envelope.family_data, expected);
        assert_eq!(found.payload, vec![i as u8, 0, 255]);
        assert_eq!(found.key, RecordKey::new("lib", format!("r{i}")));
    }
    assert_eq!(Family::ALL.len(), 18);
}

#[test]
fn access_revocation_applies_to_historical_revisions_and_idempotency_binds_metadata() {
    let (_dir, mut db) = db();
    create_domain(&mut db, "notes", DomainKind::ScientistNotebook, "owner");
    let owner = actor("notes", "owner");
    db.change_membership(
        &owner,
        &MembershipChange {
            event_id: "member-peer".into(),
            domain_id: "notes".into(),
            principal_id: "peer".into(),
            principal_kind: PrincipalKind::Agent,
            role: MemberRole::Reader,
            scopes: vec!["notebook:read".into()],
            active: true,
            idempotency_key: "grant-peer".into(),
            commit_id: "commit-peer".into(),
        },
    )
    .unwrap();
    let note = record(
        "notes",
        "note",
        "r1",
        None,
        families()[13].clone(),
        b"chapter note".to_vec(),
    );
    let first = change("note-v1", vec![note]);
    db.publish(&owner, &first).unwrap();
    let peer = actor("notes", "peer");
    assert!(
        db.read_current(&peer, &RecordKey::new("notes", "note"))
            .is_ok()
    );
    assert!(db.publish(&owner, &first).unwrap().replayed);
    let mut conflict = first.clone();
    conflict.records[0].envelope.title = "different metadata".into();
    assert!(matches!(
        db.publish(&owner, &conflict),
        Err(DatabaseError::IdempotencyConflict(_))
    ));
    let mut v2 = record(
        "notes",
        "note",
        "r2",
        Some("r1"),
        families()[13].clone(),
        b"private revision".to_vec(),
    );
    v2.envelope.access_tier = AccessTier::Private;
    db.publish(&owner, &change("note-v2", vec![v2])).unwrap();
    assert!(matches!(
        db.read_record(
            &peer,
            &RecordRef {
                key: RecordKey::new("notes", "note"),
                revision_id: "r1".into()
            }
        ),
        Err(DatabaseError::PermissionDenied(_))
    ));
    assert!(
        db.read_current(&owner, &RecordKey::new("notes", "note"))
            .is_ok()
    );
}

#[test]
fn byte_spans_are_exact_utf8_and_failed_evidence_publication_rolls_back() {
    let (_dir, mut db) = db();
    create_domain(&mut db, "lab", DomainKind::ScientificLibrary, "owner");
    let owner = actor("lab", "owner");
    let source_bytes = "A🦊é\r\n".as_bytes().to_vec();
    let mut source = record(
        "lab",
        "source",
        "s1",
        None,
        FamilyData::Source {
            kind: SourceKind::Document,
            media_type: "text/utf-8".into(),
            external_key: None,
            source_uri: None,
            source_digest: None,
            parent: None,
        },
        source_bytes.clone(),
    );
    source.format_id = "text/utf-8".into();
    let mut claim = record(
        "lab",
        "claim",
        "c1",
        None,
        families()[4].clone(),
        b"Claim supported by the cited span".to_vec(),
    );
    claim.source_bindings.push(SourceBinding {
        binding_id: "cite-fox".into(),
        occurrence_id: "occ-fox".into(),
        source: RecordRef {
            key: RecordKey::new("lab", "source"),
            revision_id: "s1".into(),
        },
        byte_start: 1,
        byte_end: 5,
        coordinate_kind: SourceCoordinateKind::Utf8Bytes,
        evidence_role: "support".into(),
    });
    db.publish(&owner, &change("source-claim", vec![source, claim]))
        .unwrap();
    let read = db
        .read_current(&owner, &RecordKey::new("lab", "claim"))
        .unwrap();
    assert_eq!(read.source_bindings.len(), 1);
    assert_eq!(
        db.read_source_span(
            &owner,
            &RecordRef {
                key: RecordKey::new("lab", "claim"),
                revision_id: "c1".into()
            },
            "cite-fox"
        )
        .unwrap(),
        "🦊".as_bytes()
    );
    let mut bad = record(
        "lab",
        "bad-claim",
        "b1",
        None,
        families()[4].clone(),
        b"bad".to_vec(),
    );
    bad.source_bindings.push(SourceBinding {
        binding_id: "bad-span".into(),
        occurrence_id: "bad-occ".into(),
        source: RecordRef {
            key: RecordKey::new("lab", "source"),
            revision_id: "s1".into(),
        },
        byte_start: 2,
        byte_end: 5,
        coordinate_kind: SourceCoordinateKind::Utf8Bytes,
        evidence_role: "support".into(),
    });
    assert!(matches!(
        db.publish(&owner, &change("bad-span", vec![bad])),
        Err(DatabaseError::InvalidUtf8Boundary)
    ));
    assert!(db.get_resource("lab::bad-claim").unwrap().is_none());
}

#[test]
fn temporal_unknown_and_reader_disclosure_are_explicit_and_branch_bounded() {
    let (_dir, mut db) = db();
    create_domain(&mut db, "wing", DomainKind::Foxglove, "owner");
    let owner = actor("wing", "owner");
    let mut early = record(
        "wing",
        "early",
        "e1",
        None,
        families()[14].clone(),
        b"reader may know this".to_vec(),
    );
    early.envelope.branch_id = Some("main".into());
    early.temporal_coordinates.push(TemporalCoordinate {
        coordinate_id: "known-chapter".into(),
        axis: TemporalAxis::Disclosure,
        calendar_id: "chapter-index".into(),
        precision: TemporalPrecision::Chapter,
        lower_bound: Some(2),
        upper_bound: Some(2),
        value_label: Some("chapter 2".into()),
        unknown_reason: None,
        branch_id: Some("main".into()),
        disclosure_ordinal: Some(2),
    });
    let mut late = record(
        "wing",
        "late",
        "l1",
        None,
        families()[14].clone(),
        b"future reveal".to_vec(),
    );
    late.envelope.branch_id = Some("main".into());
    if let FamilyData::Narrative {
        disclosure_chapter, ..
    } = &mut late.envelope.family_data
    {
        *disclosure_chapter = Some(4);
    }
    let mut secret = record(
        "wing",
        "secret",
        "x1",
        None,
        families()[14].clone(),
        b"world truth, not disclosed".to_vec(),
    );
    secret.envelope.branch_id = Some("main".into());
    if let FamilyData::Narrative {
        epistemic_layer,
        disclosure_chapter,
        ..
    } = &mut secret.envelope.family_data
    {
        *epistemic_layer = "world_truth".into();
        *disclosure_chapter = Some(1);
    }
    let mut unknown = record(
        "wing",
        "unknown-date",
        "u1",
        None,
        families()[6].clone(),
        b"event without date".to_vec(),
    );
    unknown.temporal_coordinates.push(TemporalCoordinate {
        coordinate_id: "time-unknown".into(),
        axis: TemporalAxis::EventValid,
        calendar_id: "fictional-calendar-v1".into(),
        precision: TemporalPrecision::Unknown,
        lower_bound: None,
        upper_bound: None,
        value_label: None,
        unknown_reason: Some("source gives no date".into()),
        branch_id: Some("main".into()),
        disclosure_ordinal: None,
    });
    db.publish(
        &owner,
        &change("narrative", vec![early, late, secret, unknown]),
    )
    .unwrap();
    let found = db.narrative_as_of(&owner, "wing", "main", 2, 100).unwrap();
    let ids = found
        .iter()
        .map(|r| r.key.local_id.as_str())
        .collect::<Vec<_>>();
    assert_eq!(ids, vec!["early"]);
    let unknown = db
        .read_current(&owner, &RecordKey::new("wing", "unknown-date"))
        .unwrap();
    assert_eq!(
        unknown.temporal_coordinates[0].precision,
        TemporalPrecision::Unknown
    );
    assert_eq!(
        unknown.temporal_coordinates[0].unknown_reason.as_deref(),
        Some("source gives no date")
    );
}

#[test]
fn cross_domain_references_need_an_explicit_grant_and_never_enable_listing() {
    let (_dir, mut db) = db();
    create_domain(&mut db, "library", DomainKind::ScientificLibrary, "owner");
    create_domain(&mut db, "world", DomainKind::Foxglove, "owner");
    let owner_world = actor("world", "owner");
    let target = record(
        "world",
        "place",
        "p1",
        None,
        families()[15].clone(),
        b"secret-adjacent place".to_vec(),
    );
    db.publish(&owner_world, &change("place", vec![target]))
        .unwrap();
    let source_actor = actor("library", "owner");
    assert!(matches!(
        db.read_current(&source_actor, &RecordKey::new("world", "place")),
        Err(DatabaseError::PermissionDenied(_))
    ));
    let ref_record = record(
        "library",
        "research-ref",
        "rr1",
        None,
        families()[12].clone(),
        b"research references place".to_vec(),
    );
    let mut c = change("authorized-cross-ref", vec![ref_record]);
    c.cross_domain_grants = vec![
        orraea_foundation::CrossDomainGrantChange {
            grant_id: "g-read".into(),
            source_domain_id: "library".into(),
            target_domain_id: "world".into(),
            principal_id: "owner".into(),
            permission: orraea_foundation::CrossDomainPermission::ReadContent,
            active: true,
            event_id: "e-read".into(),
        },
        orraea_foundation::CrossDomainGrantChange {
            grant_id: "g-link".into(),
            source_domain_id: "library".into(),
            target_domain_id: "world".into(),
            principal_id: "owner".into(),
            permission: orraea_foundation::CrossDomainPermission::WriteReference,
            active: true,
            event_id: "e-link".into(),
        },
    ];
    c.relations.push(orraea_foundation::MemoryRelationInput {
        relation_id: "link-1".into(),
        relation_kind: "relates_to".into(),
        from: RecordRef {
            key: RecordKey::new("library", "research-ref"),
            revision_id: "rr1".into(),
        },
        to: RecordRef {
            key: RecordKey::new("world", "place"),
            revision_id: "p1".into(),
        },
        rationale: "authorized cross-domain reference".into(),
    });
    db.publish(&source_actor, &c).unwrap();
    assert!(
        db.read_current(&source_actor, &RecordKey::new("world", "place"))
            .is_ok()
    );
    assert!(matches!(
        db.list_records(&source_actor, "world", None, None, 10),
        Err(DatabaseError::PermissionDenied(_))
    ));
}

#[test]
fn records_list_after_and_relation_seeds_enforce_acl_and_skip_private_gaps() {
    use orraea_foundation::DatabaseRepresentationExt;

    let (_dir, mut db) = db();
    create_domain(&mut db, "nb", DomainKind::ScientistNotebook, "owner");
    let owner = actor("nb", "owner");
    let reader = actor("nb", "reader");
    db.change_membership(
        &owner,
        &MembershipChange {
            event_id: "m-reader".into(),
            domain_id: "nb".into(),
            principal_id: "reader".into(),
            principal_kind: PrincipalKind::Agent,
            role: MemberRole::Reader,
            scopes: vec!["notebook:read".into()],
            active: true,
            idempotency_key: "grant-reader".into(),
            commit_id: "commit-reader".into(),
        },
    )
    .unwrap();

    // Interleave domain_shared and owner-private collaborative notes:
    // n01 (shared), n02 (private), n03 (private), n04 (shared), n05 (shared), n06 (private), n07 (shared)
    let mut recs = Vec::new();
    for (id, tier) in [
        ("n01", AccessTier::DomainShared),
        ("n02", AccessTier::Private),
        ("n03", AccessTier::Private),
        ("n04", AccessTier::DomainShared),
        ("n05", AccessTier::DomainShared),
        ("n06", AccessTier::Private),
        ("n07", AccessTier::DomainShared),
    ] {
        let mut r = record(
            "nb",
            id,
            &format!("r-{id}"),
            None,
            families()[13].clone(),
            format!("payload {id}").into_bytes(),
        );
        r.envelope.access_tier = tier;
        recs.push(r);
    }
    let mut pub_c = change("pub-interleaved", recs);
    // Link shared n04 -> n07, and link private n02 -> n06
    pub_c.relations.push(orraea_foundation::MemoryRelationInput {
        relation_id: "rel-shared".into(),
        relation_kind: "derived_from".into(),
        from: RecordRef {
            key: RecordKey::new("nb", "n04"),
            revision_id: "r-n04".into(),
        },
        to: RecordRef {
            key: RecordKey::new("nb", "n07"),
            revision_id: "r-n07".into(),
        },
        rationale: "shared derivation".into(),
    });
    pub_c.relations.push(orraea_foundation::MemoryRelationInput {
        relation_id: "rel-private".into(),
        relation_kind: "derived_from".into(),
        from: RecordRef {
            key: RecordKey::new("nb", "n02"),
            revision_id: "r-n02".into(),
        },
        to: RecordRef {
            key: RecordKey::new("nb", "n06"),
            revision_id: "r-n06".into(),
        },
        rationale: "private derivation".into(),
    });
    db.publish(&owner, &pub_c).unwrap();

    // Paginate with limit=2 as reader: private n02/n03/n06 must never appear OR waste LIMIT slots!
    let p1 = db
        .list_records_after(&reader, "nb", None, None, None, 2)
        .unwrap();
    let ids1: Vec<&str> = p1.iter().map(|r| r.key.local_id.as_str()).collect();
    assert_eq!(ids1, vec!["n01", "n04"]);

    let p2 = db
        .list_records_after(&reader, "nb", None, None, Some("n04"), 2)
        .unwrap();
    let ids2: Vec<&str> = p2.iter().map(|r| r.key.local_id.as_str()).collect();
    assert_eq!(ids2, vec!["n05", "n07"]);

    let p3 = db
        .list_records_after(&reader, "nb", None, None, Some("n07"), 2)
        .unwrap();
    assert!(p3.is_empty());

    // Relation seeds in a domain with 0 Family::Scientific records:
    // Reader sees ONLY shared n04 and n07; owner sees n02, n04, n06, n07.
    let reader_seeds: Vec<String> = db
        .list_relation_seed_records(&reader, "nb", 16)
        .unwrap()
        .into_iter()
        .map(|r| r.key.local_id)
        .collect();
    assert_eq!(reader_seeds, vec!["n04", "n07"]);

    let owner_seeds: Vec<String> = db
        .list_relation_seed_records(&owner, "nb", 16)
        .unwrap()
        .into_iter()
        .map(|r| r.key.local_id)
        .collect();
    assert_eq!(owner_seeds, vec!["n02", "n04", "n06", "n07"]);

    // Graph snapshot ACL enforcement, commit-head check, and pagination:
    let snap_reader = db
        .query_graph_snapshot("reader", &["nb".into()], &[], 128, 256, 0, false)
        .unwrap();
    assert!(!snap_reader.generation_commit_id.is_empty());
    assert!(!snap_reader.truncated);
    assert_eq!(snap_reader.total_authorized_nodes, 2);
    assert_eq!(snap_reader.total_authorized_edges, 1);
    let r_ids: Vec<&str> = snap_reader.nodes.iter().map(|n| n.local_id.as_str()).collect();
    assert_eq!(r_ids, vec!["n04", "n07"]);
    assert_eq!(snap_reader.edges[0].relation_id, "rel-shared");
    assert_eq!(snap_reader.edges[0].relation_kind, "derived_from");
    assert_eq!(snap_reader.edges[0].rationale, "shared derivation");
    assert!(snap_reader.nodes.iter().all(|n| n.is_current && !n.payload_digest.is_empty()));

    let snap_commit_only = db
        .query_graph_snapshot("reader", &["nb".into()], &[], 128, 256, 0, true)
        .unwrap();
    assert_eq!(
        snap_commit_only.generation_commit_id,
        snap_reader.generation_commit_id
    );
    assert!(snap_commit_only.nodes.is_empty());
    assert!(snap_commit_only.edges.is_empty());
    assert!(!snap_commit_only.truncated);

    let snap_page = db
        .query_graph_snapshot("reader", &["nb".into()], &[], 1, 256, 0, false)
        .unwrap();
    assert!(snap_page.truncated);
    assert_eq!(snap_page.nodes.len(), 1);
    assert_eq!(snap_page.total_authorized_nodes, 2);
    assert_eq!(snap_page.total_authorized_edges, 1);

    let snap_owner = db
        .query_graph_snapshot("owner", &["nb".into()], &[], 128, 256, 0, false)
        .unwrap();
    assert_eq!(snap_owner.total_authorized_nodes, 4);
    assert_eq!(snap_owner.total_authorized_edges, 2);

    // Unauthorized domain must be denied.
    let denied = db.query_graph_snapshot("stranger", &["nb".into()], &[], 128, 256, 0, false);
    assert!(matches!(denied, Err(DatabaseError::PermissionDenied(_))));
}
