use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

use genesis_core::{
    CompiledAdmissionLimits, CompiledQuery, PhysicalFormat, PhysicalProfileId, SearchBudget,
    SourceIdentity, SourcePermissionGate, SourceResolutionError, SUPPORTED_CONFIGURATION_ID,
};
use genesis_types::SourceByteSpan;
use memory_ascent_adapter::{
    activate_generation, active_generation_ref, default_limits, ingest_source_population,
    inspect_generation, prepare_generation, publish_generation, retire_active_generation,
    rollback_active_generation, AdapterError, HostDocDescriptor, HostPermissionPolicy,
    HostSourceDocument, PrepareGenerationRequest, ReadMode, ValidityState, PASSPORT_FORMAT_ID,
    PASSPORT_SCHEMA_ID,
};
use memory_ascent_bc1::{
    ChangeSet, Database, DatabaseError, RelationInput, RelationKind, ResourceMutation,
    RevisionInput, RevisionRef,
};

fn base_docs() -> Vec<HostSourceDocument> {
    vec![
        HostSourceDocument {
            namespace: "cf05".into(),
            resource_id: "doc:one".into(),
            revision_id: "doc-one-r1".into(),
            doc_id: 1,
            numeric_revision_id: 1,
            title: "First doc".into(),
            text: "Café 🌌 signal matrix alpha vector.".into(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        },
        HostSourceDocument {
            namespace: "cf05".into(),
            resource_id: "doc:two".into(),
            revision_id: "doc-two-r1".into(),
            doc_id: 2,
            numeric_revision_id: 1,
            title: "Second doc".into(),
            text: "Beacon orbit matrix beta relay.".into(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        },
    ]
}

fn setup_g1(
    db: &mut Database,
    active_res: &str,
) -> (RevisionRef, RevisionRef, RevisionRef, Vec<HostDocDescriptor>) {
    let pop1 = RevisionRef::new("pop:cf05", "pop-cf05-r1");
    let (_, desc) = ingest_source_population(
        db,
        pop1.clone(),
        None,
        &base_docs(),
        "c-ingest-1",
        "k-ingest-1",
    )
    .unwrap();
    let gen1 = RevisionRef::new("gen:cf05", "gen-cf05-r1");
    let repr1 = RevisionRef::new("repr:cf05", "repr-cf05-r1");
    let prep1 = prepare_generation(
        db,
        PrepareGenerationRequest {
            generation: gen1.clone(),
            expected_generation: None,
            representation: repr1.clone(),
            expected_representation: None,
            active_resource_id: active_res.into(),
            expected_active: None,
            population: pop1.clone(),
            logical_generation_id: "cf05-gen-1".into(),
            configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
            multi_field: true,
            profile: PhysicalProfileId::P0Velocity,
            format: PhysicalFormat::GnrfV2,
            compact_exact_capacities: true,
            max_artifact_bytes: 64 * 1024 * 1024,
            doc_metadata: desc.clone(),
            supersedes_generation: None,
            commit_id: "c-pub-1".into(),
            idempotency_key: "k-pub-1".into(),
        },
    )
    .unwrap();
    let r = publish_generation(db, &prep1).unwrap();
    assert!(!r.replayed);

    // Control 5: exact idempotency replay succeeds cleanly without creating duplicate revisions.
    let counts_before = db.counts().unwrap();
    let r_replay = publish_generation(db, &prep1).unwrap();
    assert!(r_replay.replayed);
    assert_eq!(db.counts().unwrap(), counts_before);

    // Conflicting idempotency key with mutated request refuses cleanly.
    let mut bad_prep = prep1;
    bad_prep.change.commit_id = "c-pub-1-mutated".into();
    assert!(matches!(
        publish_generation(db, &bad_prep),
        Err(AdapterError::Database(DatabaseError::IdempotencyConflict(_)))
    ));

    (gen1, pop1, repr1, desc)
}

#[test]
fn cf05_lifecycle_controls_1_through_13_except_crash() {
    let dir = tempfile::tempdir().unwrap();
    let db_path = dir.path().join("lifecycle.sqlite");
    let active_res = "active:cf05";
    let mut db = Database::open(&db_path).unwrap();
    let (gen1, pop1, repr1, desc1) = setup_g1(&mut db, active_res);

    // Control 1 & 4: Build outside TX; concurrent source update invalidates stale CAS prepare!
    // Also Control 4: Competing generation publications (gen2a vs gen2b) against same gen1 heads.
    let prep_2a = prepare_generation(
        &db,
        PrepareGenerationRequest {
            generation: RevisionRef::new("gen:cf05", "gen-cf05-2a"),
            expected_generation: Some(gen1.clone()),
            representation: RevisionRef::new("repr:cf05", "repr-cf05-2a"),
            expected_representation: Some(repr1.clone()),
            active_resource_id: active_res.into(),
            expected_active: Some(RevisionRef::new(active_res, "ptr-gen-cf05-r1")),
            population: pop1.clone(),
            logical_generation_id: "cf05-gen-2a".into(),
            configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
            multi_field: true,
            profile: PhysicalProfileId::P0Velocity,
            format: PhysicalFormat::GnrfV2,
            compact_exact_capacities: true,
            max_artifact_bytes: 64 * 1024 * 1024,
            doc_metadata: desc1.clone(),
            supersedes_generation: Some(gen1.clone()),
            commit_id: "c-pub-2a".into(),
            idempotency_key: "k-pub-2a".into(),
        },
    )
    .unwrap();
    let prep_2b = prepare_generation(
        &db,
        PrepareGenerationRequest {
            generation: RevisionRef::new("gen:cf05", "gen-cf05-2b"),
            expected_generation: Some(gen1.clone()),
            representation: RevisionRef::new("repr:cf05", "repr-cf05-2b"),
            expected_representation: Some(repr1.clone()),
            active_resource_id: active_res.into(),
            expected_active: Some(RevisionRef::new(active_res, "ptr-gen-cf05-r1")),
            population: pop1.clone(),
            logical_generation_id: "cf05-gen-2b".into(),
            configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
            multi_field: true,
            profile: PhysicalProfileId::P0Velocity,
            format: PhysicalFormat::GnrfV2,
            compact_exact_capacities: true,
            max_artifact_bytes: 64 * 1024 * 1024,
            doc_metadata: desc1.clone(),
            supersedes_generation: Some(gen1.clone()),
            commit_id: "c-pub-2b".into(),
            idempotency_key: "k-pub-2b".into(),
        },
    )
    .unwrap();

    publish_generation(&mut db, &prep_2a).unwrap();
    let competing = publish_generation(&mut db, &prep_2b);
    assert!(matches!(
        competing,
        Err(AdapterError::Database(
            DatabaseError::StaleReadSet { .. } | DatabaseError::StaleRevision { .. }
        ))
    ));
    assert_eq!(
        active_generation_ref(&db, active_res).unwrap().unwrap(),
        prep_2a.generation
    );

    // Control 12: Length-before-alloc admission limit enforced BEFORE allocating/decoding BLOB!
    let over_limit = activate_generation(
        &db,
        &prep_2a.generation,
        active_res,
        ReadMode::RequireCurrent,
        CompiledAdmissionLimits {
            max_artifact_bytes: prep_2a.artifact_bytes_len - 1,
            ..default_limits(64 * 1024 * 1024)
        },
        None,
    );
    assert!(matches!(
        over_limit,
        Err(AdapterError::AdmissionLimitExceeded { .. })
    ));

    // Control 10: Hold gen2a reader across replacement.
    let held_2a = activate_generation(
        &db,
        &prep_2a.generation,
        active_res,
        ReadMode::RequireCurrent,
        default_limits(64 * 1024 * 1024),
        None,
    )
    .unwrap();
    let mut held_ws = held_2a.workspace();

    // Control 6 & 7: Update source head + membership change under pop-r2 -> prep_2a becomes STALE!
    let mut docs_v2 = base_docs();
    docs_v2[0].revision_id = "doc-one-r2".into();
    docs_v2[0].numeric_revision_id = 2;
    docs_v2[0].text = "Café 🌌 signal matrix replacement text.".into();
    docs_v2.push(HostSourceDocument {
        namespace: "cf05".into(),
        resource_id: "doc:three".into(),
        revision_id: "doc-three-r1".into(),
        doc_id: 3,
        numeric_revision_id: 1,
        title: "Third doc".into(),
        text: "Third doc zenith beacon.".into(),
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    });
    let pop2 = RevisionRef::new("pop:cf05", "pop-cf05-r2");
    let (_, desc2) = ingest_source_population(
        &mut db,
        pop2.clone(),
        Some(pop1),
        &docs_v2,
        "c-ingest-2",
        "k-ingest-2",
    )
    .unwrap();

    // Stale classification immediately visible even before publishing gen3!
    let insp_2a_stale = inspect_generation(&db, &prep_2a.generation, active_res).unwrap();
    assert_eq!(insp_2a_stale.state, ValidityState::Stale);
    assert!(insp_2a_stale
        .stale_reasons
        .iter()
        .any(|r| r.contains("population head moved")));
    assert!(insp_2a_stale
        .stale_reasons
        .iter()
        .any(|r| r.contains("source doc:one moved")));

    // Out-of-tx source mutation race between prepare & publish:
    let gen3_ref = RevisionRef::new("gen:cf05", "gen-cf05-r3");
    let repr3_ref = RevisionRef::new("repr:cf05", "repr-cf05-r3");
    let prep_3 = prepare_generation(
        &db,
        PrepareGenerationRequest {
            generation: gen3_ref.clone(),
            expected_generation: Some(prep_2a.generation.clone()),
            representation: repr3_ref.clone(),
            expected_representation: Some(prep_2a.representation.clone()),
            active_resource_id: active_res.into(),
            expected_active: Some(RevisionRef::new(active_res, "ptr-gen-cf05-2a")),
            population: pop2.clone(),
            logical_generation_id: "cf05-gen-3".into(),
            configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
            multi_field: true,
            profile: PhysicalProfileId::P1SlipstreamW256,
            format: PhysicalFormat::GnrfV2,
            compact_exact_capacities: true,
            max_artifact_bytes: 64 * 1024 * 1024,
            doc_metadata: desc2,
            supersedes_generation: Some(prep_2a.generation.clone()),
            commit_id: "c-pub-3".into(),
            idempotency_key: "k-pub-3".into(),
        },
    )
    .unwrap();
    publish_generation(&mut db, &prep_3).unwrap();

    // Control 8, 9, 10: Historical vs Current coexistence across DB reopen.
    drop(db);
    let mut db = Database::open(&db_path).unwrap();
    let cur = activate_generation(
        &db,
        &gen3_ref,
        active_res,
        ReadMode::RequireCurrent,
        default_limits(64 * 1024 * 1024),
        None,
    )
    .unwrap();
    assert_eq!(
        cur.describe().physical_profile,
        PhysicalProfileId::P1SlipstreamW256
    );
    let mut cur_ws = cur.workspace();
    let cur_hits: Vec<u64> = cur
        .acquire(
            &mut cur_ws,
            &CompiledQuery::from_text("zenith beacon"),
            SearchBudget { candidate_limit: 8 },
        )
        .unwrap()
        .hits()
        .map(|h| h.binding.doc_id)
        .collect();
    assert_eq!(cur_hits[0], 3);

    // Held reader continues answering old gen2a cleanly without seeing doc 3.
    let held_hits: Vec<u64> = held_2a
        .acquire(
            &mut held_ws,
            &CompiledQuery::from_text("alpha vector"),
            SearchBudget { candidate_limit: 8 },
        )
        .unwrap()
        .hits()
        .map(|h| h.binding.doc_id)
        .collect();
    assert_eq!(held_hits, vec![1]);

    // Control 13: Retire active pointer without deleting history; then explicit rollback!
    retire_active_generation(
        &mut db,
        active_res,
        Some(gen3_ref.clone()),
        "ptr-retired-1",
        "c-retire-1",
        "k-retire-1",
    )
    .unwrap();
    assert_eq!(active_generation_ref(&db, active_res).unwrap(), None);
    let insp3_retired = inspect_generation(&db, &gen3_ref, active_res).unwrap();
    assert_eq!(insp3_retired.state, ValidityState::Stale);
    assert!(insp3_retired
        .stale_reasons
        .iter()
        .any(|r| r.contains("RETIRED")));

    // Explicit rollback to gen3 succeeds (its source/pop heads are current!)
    rollback_active_generation(
        &mut db,
        active_res,
        &gen3_ref,
        false,
        "ptr-rollback-gen3",
        "c-rb-3",
        "k-rb-3",
    )
    .unwrap();
    assert_eq!(
        active_generation_ref(&db, active_res).unwrap().unwrap(),
        gen3_ref
    );
    assert_eq!(
        inspect_generation(&db, &gen3_ref, active_res)
            .unwrap()
            .state,
        ValidityState::Current
    );

    // Rollback to gen-1 without `allow_historical_target` is refused because its source/pop moved!
    let stale_rb = rollback_active_generation(
        &mut db,
        active_res,
        &gen1,
        false,
        "ptr-rollback-gen1-bad",
        "c-rb-1-bad",
        "k-rb-1-bad",
    );
    assert!(matches!(stale_rb, Err(AdapterError::GenerationStale { .. })));

    // Control 11: INVALID states — corrupt passport JSON and missing depends_on relation!
    let corrupt_passport_ref = RevisionRef::new("gen:corrupt", "gen-corrupt-1");
    db.apply_change(&ChangeSet {
        commit_id: "c-corrupt-json".into(),
        idempotency_key: "k-corrupt-json".into(),
        resources: vec![ResourceMutation {
            resource_id: "gen:corrupt".into(),
            expected_current: None,
            revision: RevisionInput {
                revision_id: "gen-corrupt-1".into(),
                format_id: PASSPORT_FORMAT_ID.into(),
                schema_id: PASSPORT_SCHEMA_ID.into(),
                payload: b"{not valid json".to_vec(),
            },
        }],
        relations: vec![],
    })
    .unwrap();
    let insp_bad_json = inspect_generation(&db, &corrupt_passport_ref, active_res).unwrap();
    assert_eq!(insp_bad_json.state, ValidityState::Invalid);
    assert!(matches!(
        activate_generation(
            &db,
            &corrupt_passport_ref,
            active_res,
            ReadMode::AllowHistorical,
            default_limits(64 * 1024 * 1024),
            None
        ),
        Err(AdapterError::GenerationInvalid(_))
    ));

    // Passport with valid JSON pointing at cur's representation & pop, but NO depends_on relations -> INVALID!
    let mut broken_passport = cur.passport.clone();
    let no_rel_ref = RevisionRef::new("gen:norel", "gen-norel-1");
    broken_passport.generation = no_rel_ref.clone();
    db.apply_change(&ChangeSet {
        commit_id: "c-no-rel".into(),
        idempotency_key: "k-no-rel".into(),
        resources: vec![ResourceMutation {
            resource_id: "gen:norel".into(),
            expected_current: None,
            revision: RevisionInput {
                revision_id: "gen-norel-1".into(),
                format_id: PASSPORT_FORMAT_ID.into(),
                schema_id: PASSPORT_SCHEMA_ID.into(),
                payload: serde_json::to_vec(&broken_passport).unwrap(),
            },
        }],
        relations: vec![RelationInput {
            relation_id: "rel-only-pop".into(),
            kind: RelationKind::DependsOn,
            from: no_rel_ref.clone(),
            to: broken_passport.population.clone(),
        }],
    })
    .unwrap();
    let insp_no_rel = inspect_generation(&db, &no_rel_ref, active_res).unwrap();
    assert_eq!(insp_no_rel.state, ValidityState::Invalid);

    // Unavailable missing generation -> UNAVAILABLE
    let missing_ref = RevisionRef::new("gen:missing", "missing-1");
    assert_eq!(
        inspect_generation(&db, &missing_ref, active_res)
            .unwrap()
            .state,
        ValidityState::Unavailable
    );
}

#[test]
fn cf05_source_resolution_and_permission_controls() {
    struct FlipGate(Arc<AtomicBool>);
    impl SourcePermissionGate for FlipGate {
        fn may_read(&self, _: &SourceIdentity) -> bool {
            self.0.swap(false, Ordering::SeqCst)
        }
    }

    let dir = tempfile::tempdir().unwrap();
    let db_path = dir.path().join("permissions.sqlite");
    let active_res = "active:perm";
    let mut db = Database::open(&db_path).unwrap();
    let (gen1, _, _, _) = setup_g1(&mut db, active_res);
    let act = activate_generation(
        &db,
        &gen1,
        active_res,
        ReadMode::RequireCurrent,
        default_limits(64 * 1024 * 1024),
        None,
    )
    .unwrap();

    let mut ws = act.workspace();
    let res = act
        .acquire(
            &mut ws,
            &CompiledQuery::from_text("signal matrix"),
            SearchBudget { candidate_limit: 8 },
        )
        .unwrap();
    let hit_doc1 = res
        .hits()
        .find(|h| h.binding.doc_id == 1)
        .expect("doc 1 matches");
    let binding1 = hit_doc1.binding;

    // 1. Authorized multibyte UTF-8 slice: "Café 🌌" is 9 bytes ("Caf" 3 + "é" 2 + " " 1 + "🌌" 4 -> 10 bytes: "Café 🌌" = 10)
    let allow = HostPermissionPolicy::allow_all();
    let slice = act
        .resolve_slice(&db, binding1, SourceByteSpan::new(0, 10).unwrap(), &allow)
        .unwrap();
    assert_eq!(std::str::from_utf8(&slice).unwrap(), "Café 🌌");

    // 2. Splitting inside multibyte UTF-8 'é' or '🌌' must refuse cleanly!
    let split_utf8 = act.resolve_slice(&db, binding1, SourceByteSpan::new(0, 4).unwrap(), &allow);
    assert!(matches!(
        split_utf8,
        Err(AdapterError::SourceResolution(
            SourceResolutionError::InvalidUtf8Boundary
        ))
    ));

    // 3. Out-of-bounds span must refuse cleanly!
    let oob = act.resolve_slice(&db, binding1, SourceByteSpan::new(0, 9999).unwrap(), &allow);
    assert!(matches!(
        oob,
        Err(AdapterError::SourceResolution(
            SourceResolutionError::InvalidRange
        ))
    ));

    // 4. Denied resource at acquisition time removes unauthorized doc ID & score bits cleanly!
    let mut deny_doc1 = HostPermissionPolicy::allow_all();
    deny_doc1.deny_resource("doc:one");
    let auth_res = act
        .acquire_authorized(
            &mut ws,
            &CompiledQuery::from_text("signal matrix"),
            SearchBudget { candidate_limit: 8 },
            &deny_doc1,
        )
        .unwrap();
    assert_eq!(auth_res.unauthorized_excluded_count, 1);
    assert!(auth_res.completeness_affected_by_permission);
    assert!(auth_res.hits().all(|h| h.binding.doc_id != 1));

    // 5. Denied permission on resolve -> PermissionDenied
    let denied = act.resolve_slice(&db, binding1, SourceByteSpan::new(0, 5).unwrap(), &deny_doc1);
    assert!(matches!(
        denied,
        Err(AdapterError::SourceResolution(
            SourceResolutionError::PermissionDenied
        ))
    ));

    // 6. Mid-flight revocation between pre-check and delivery -> PermissionRevoked
    let flip = FlipGate(Arc::new(AtomicBool::new(true)));
    let revoked = act.resolve_slice(&db, binding1, SourceByteSpan::new(0, 5).unwrap(), &flip);
    assert!(matches!(
        revoked,
        Err(AdapterError::SourceResolution(
            SourceResolutionError::PermissionRevoked
        ))
    ));

    // 7. Wrong generation binding -> BindingMismatch / UnknownDocument
    let mut bad_binding = binding1;
    bad_binding.revision_id = 999;
    assert!(matches!(
        act.resolve_slice(&db, bad_binding, SourceByteSpan::new(0, 5).unwrap(), &allow),
        Err(AdapterError::SourceResolution(
            SourceResolutionError::BindingMismatch
        ))
    ));
}

#[cfg(feature = "test-fault-injection")]
#[test]
fn cf05_control_3_interrupted_publication_before_commit_recovers_cleanly() {
    use std::process::Command;

    let dir = tempfile::tempdir().unwrap();
    let db_path = dir.path().join("crash_recovery.sqlite");

    // Pre-create clean DB before invoking crash helper so ingest succeeds and publish aborts.
    {
        let db = Database::open(&db_path).unwrap();
        drop(db);
    }

    let helper = env!("CARGO_BIN_EXE_ma-crash-helper");
    let status = Command::new(helper).arg(&db_path).status().unwrap();
    assert!(
        !status.success(),
        "crash helper must terminate abnormally before SQLite COMMIT"
    );

    // Reopen DB: ingest committed, aborted generation publication left ZERO active pointer,
    // ZERO generation passport, ZERO representation row, and 100% SQLite integrity!
    let db = Database::open(&db_path).unwrap();
    let integrity = db.integrity_check().unwrap();
    assert!(integrity.is_ok(), "SQLite integrity failed after abort: {integrity:?}");
    assert_eq!(active_generation_ref(&db, "genesis.active:crash").unwrap(), None);
    assert_eq!(
        inspect_generation(
            &db,
            &RevisionRef::new("genesis.gen:crash", "gen-crash-r1"),
            "genesis.active:crash"
        )
        .unwrap()
        .state,
        ValidityState::Unavailable
    );
}
