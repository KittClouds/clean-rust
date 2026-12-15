//! PH-04A / PH-04C / PH-04D / PH-04H Verification Suite (Memory Ascent BC1-03 native integration):
//! - Isolated BC1 store creation & supersession via external ChangeSet consumer
//! - ReadOnly authorization verification (ChangeSetApply refused via dispatch_native)
//! - Exact UTF-8 interval resolution, wrong resource/revision/namespace/digest/algorithm/boundary checks
//! - Distinct sources with identical bytes preserved distinct
//! - Source supersession: AllowHistorical vs RequireCurrent
//! - SQLite backup & restore verification
//! - Multi-source budgets, oversized >65,536B refusal, cancellation, and ContinuationPin mismatch

use dragonfly_alex::ScopeKey;
use memory_ascent_bc1_03::{
    dispatch_native, AuthorizationPolicy, ChangeSet, Database, NativeOperation, RelationInput,
    RelationKind, ResourceMutation, RevisionInput, RevisionRef, WriteScope,
};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::{
    acquire_conserved_in_source, occurrences_for_identities, AcquisitionBudget, AuthorityEntry,
    AuthorityInstance, AuthorizedSourcePopulation, Bc1SourceProvider, Change, ConservationError,
    ContinuationPin, DigestAlgorithm, DimensionCurrency, DurableSourceBinding, IdentityRef,
    LexicalProfile, Lifecycle, MultiSourceBudget, MultiSourceIncompleteReason,
    PermissiveSourceAccess, PharosLexicon, PopulationMode, ReadPolicy, ReverseInterpretation,
    SourceAccessContext, SourceProvider, SourceProviderError,
};
use std::collections::BTreeSet;
use std::sync::atomic::AtomicBool;
use tempfile::tempdir;

fn entry(local_id: u64, label: &str, aliases: Vec<&str>) -> AuthorityEntry {
    AuthorityEntry {
        local_id,
        label: label.to_owned(),
        aliases: aliases.into_iter().map(str::to_owned).collect(),
        kind: None,
        scope: ScopeKey::default(),
        lifecycle: Lifecycle::Live,
    }
}

#[test]
fn bc1_source_lifecycle_digest_separation_intervals_supersession_and_backup() {
    let dir = tempdir().unwrap();
    let db_path = dir.path().join("bc1_store.sqlite");
    let backup_path = dir.path().join("bc1_backup.sqlite");
    let mut db = Database::open(&db_path).unwrap();

    // Verify ReadOnly NativeOperation policy denies external ChangeSetApply writes.
    let err_ro = dispatch_native(
        &mut db,
        AuthorizationPolicy::ReadOnly,
        &WriteScope {
            scope_id: "s".into(),
            resource_prefix: "doc://".into(),
        },
        NativeOperation::ChangeSetApply {
            scope_id: "s".into(),
            operation_class: "write".into(),
            change: ChangeSet {
                commit_id: "ro-attempt".into(),
                idempotency_key: "ik-ro".into(),
                resources: vec![],
                relations: vec![],
            },
            expected_heads: vec![],
        },
    )
    .unwrap_err();
    assert_eq!(err_ro.code, "ACCESS_DENIED");

    // External test consumer provisions two distinct sources with identical bytes (including multibyte Café).
    let shared_bytes = "Harbor Beacon near Café.".as_bytes().to_vec();
    db.apply_change(&ChangeSet {
        commit_id: "c1".into(),
        idempotency_key: "ik1".into(),
        resources: vec![
            ResourceMutation {
                resource_id: "doc://alpha".into(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: "alpha-r1".into(),
                    format_id: "text/utf-8".into(),
                    schema_id: "ph04/v1".into(),
                    payload: shared_bytes.clone(),
                },
            },
            ResourceMutation {
                resource_id: "doc://beta".into(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: "beta-r1".into(),
                    format_id: "text/utf-8".into(),
                    schema_id: "ph04/v1".into(),
                    payload: shared_bytes,
                },
            },
        ],
        relations: vec![],
    })
    .unwrap();

    let inst = AuthorityInstance::new("bc1-auth", "pharos.id/v1").unwrap();
    let mut auth = FixtureAuthority::with_explicit_withdrawals(inst.clone());
    auth.commit(vec![Change::Upsert(entry(
        1,
        "Café",
        vec!["Harbor Beacon"],
    ))]);
    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&auth).unwrap();
    let g1 = lex.build_generation().unwrap();

    let provider = Bc1SourceProvider::new(&db, "bc1-inst-1", "ns-archive");

    // Acquire both resources: identical bytes MUST preserve distinct resource bindings.
    let acq_a = acquire_conserved_in_source(
        &lex,
        &g1,
        &provider,
        &RevisionRef::new("doc://alpha", "alpha-r1"),
        &[&auth],
        &PermissiveSourceAccess,
        ReadPolicy::RequireCurrent,
        PopulationMode::SelectedPopulation,
        ReverseInterpretation::ObservedIdentity,
        &ScopeKey::default(),
        AcquisitionBudget::FROZEN,
    )
    .unwrap();
    let acq_b = acquire_conserved_in_source(
        &lex,
        &g1,
        &provider,
        &RevisionRef::new("doc://beta", "beta-r1"),
        &[&auth],
        &PermissiveSourceAccess,
        ReadPolicy::RequireCurrent,
        PopulationMode::SelectedPopulation,
        ReverseInterpretation::ObservedIdentity,
        &ScopeKey::default(),
        AcquisitionBudget::FROZEN,
    )
    .unwrap();
    assert_eq!(acq_a.occurrences.len(), 2);
    assert_ne!(
        acq_a.occurrences[0].source_binding,
        acq_b.occurrences[0].source_binding
    );
    assert_eq!(
        acq_a.occurrences[1].source_binding.digest_algorithm,
        DigestAlgorithm::Sha256
    );
    assert_eq!(
        provider
            .resolve_verified_interval(&acq_a.occurrences[1].source_binding)
            .unwrap(),
        "Café"
    );

    // Wrong digest, wrong DigestAlgorithm (Blake3 vs Sha256 digest mismatch), wrong namespace,
    // wrong instance, mid-UTF-8 boundary (splitting 'é' inside "Café"), and out-of-bounds (no clamping!) all refuse.
    let cafe_binding = &acq_a.occurrences[1].source_binding;
    assert!(matches!(
        provider.resolve_verified_interval(&DurableSourceBinding {
            store_namespace: "wrong-ns".into(),
            ..cafe_binding.clone()
        }),
        Err(SourceProviderError::NamespaceMismatch { .. })
    ));
    assert!(matches!(
        provider.resolve_verified_interval(&DurableSourceBinding {
            store_instance: "wrong-inst".into(),
            ..cafe_binding.clone()
        }),
        Err(SourceProviderError::InstanceMismatch { .. })
    ));
    assert!(matches!(
        provider.resolve_verified_interval(&DurableSourceBinding {
            digest_algorithm: DigestAlgorithm::Blake3,
            ..cafe_binding.clone()
        }),
        Err(SourceProviderError::DigestMismatch {
            algorithm: DigestAlgorithm::Blake3,
            ..
        })
    ));
    assert!(matches!(
        provider.resolve_verified_interval(&DurableSourceBinding {
            content_digest: [0xAA; 32],
            ..cafe_binding.clone()
        }),
        Err(SourceProviderError::DigestMismatch {
            algorithm: DigestAlgorithm::Sha256,
            ..
        })
    ));
    assert!(matches!(
        provider.resolve_verified_interval(&DurableSourceBinding {
            interval: (cafe_binding.interval.0, cafe_binding.interval.1 - 1),
            ..cafe_binding.clone()
        }),
        Err(SourceProviderError::InvalidUtf8Boundary { .. })
    ));
    assert!(matches!(
        provider.resolve_verified_interval(&DurableSourceBinding {
            interval: (0, 9999),
            ..cafe_binding.clone()
        }),
        Err(SourceProviderError::InvalidInterval { .. })
    ));

    // Backup before superseding doc://alpha -> r2.
    db.create_backup(&backup_path).unwrap();

    db.apply_change(&ChangeSet {
        commit_id: "c2".into(),
        idempotency_key: "ik2".into(),
        resources: vec![ResourceMutation {
            resource_id: "doc://alpha".into(),
            expected_current: Some(RevisionRef::new("doc://alpha", "alpha-r1")),
            revision: RevisionInput {
                revision_id: "alpha-r2".into(),
                format_id: "text/utf-8".into(),
                schema_id: "ph04/v1".into(),
                payload: b"Nothing historical here.".to_vec(),
            },
        }],
        relations: vec![RelationInput {
            relation_id: "rel-sup-1".into(),
            kind: RelationKind::Supersedes,
            from: RevisionRef::new("doc://alpha", "alpha-r2"),
            to: RevisionRef::new("doc://alpha", "alpha-r1"),
        }],
    })
    .unwrap();

    let provider2 = Bc1SourceProvider::new(&db, "bc1-inst-1", "ns-archive");
    assert_eq!(
        provider2
            .supersedes(&RevisionRef::new("doc://alpha", "alpha-r2"))
            .unwrap(),
        vec![RevisionRef::new("doc://alpha", "alpha-r1")]
    );

    // Current read on superseded r1 MUST fail closed with DimensionCurrency::Superseded.
    let err_stale = acquire_conserved_in_source(
        &lex,
        &g1,
        &provider2,
        &RevisionRef::new("doc://alpha", "alpha-r1"),
        &[&auth],
        &PermissiveSourceAccess,
        ReadPolicy::RequireCurrent,
        PopulationMode::SelectedPopulation,
        ReverseInterpretation::ObservedIdentity,
        &ScopeKey::default(),
        AcquisitionBudget::FROZEN,
    )
    .unwrap_err();
    match err_stale {
        ConservationError::NotCurrent(report) => {
            assert!(matches!(
                report.source,
                DimensionCurrency::Superseded { .. }
            ));
        }
        other => panic!("expected NotCurrent(Superseded), got {other:?}"),
    }

    // Historical read on r1 succeeds while preserving r1's original evidence!
    let hist = acquire_conserved_in_source(
        &lex,
        &g1,
        &provider2,
        &RevisionRef::new("doc://alpha", "alpha-r1"),
        &[&auth],
        &PermissiveSourceAccess,
        ReadPolicy::AllowHistorical,
        PopulationMode::SelectedPopulation,
        ReverseInterpretation::ObservedIdentity,
        &ScopeKey::default(),
        AcquisitionBudget::FROZEN,
    )
    .unwrap();
    assert_eq!(hist.occurrences.len(), 2);

    // Backup DB retains pre-supersession head r1 cleanly!
    let backup_db = Database::open(&backup_path).unwrap();
    let backup_provider = Bc1SourceProvider::new(&backup_db, "bc1-inst-1", "ns-archive");
    assert_eq!(
        backup_provider
            .inspect_head("doc://alpha")
            .unwrap()
            .unwrap()
            .current_revision_id,
        "alpha-r1"
    );
}

#[test]
fn multi_source_budgets_oversized_refusal_cancellation_and_continuation_pins() {
    let dir = tempdir().unwrap();
    let db_path = dir.path().join("bc1_budgets.sqlite");
    let mut db = Database::open(&db_path).unwrap();

    let big_payload = vec![b'a'; 70_000]; // Exceeds 65,536B frozen bound!
    db.apply_change(&ChangeSet {
        commit_id: "cb1".into(),
        idempotency_key: "ikb1".into(),
        resources: vec![
            ResourceMutation {
                resource_id: "doc://small".into(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: "small-r1".into(),
                    format_id: "text/utf-8".into(),
                    schema_id: "ph04/v1".into(),
                    payload: b"Harbor Beacon".to_vec(),
                },
            },
            ResourceMutation {
                resource_id: "doc://oversized".into(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: "oversized-r1".into(),
                    format_id: "text/utf-8".into(),
                    schema_id: "ph04/v1".into(),
                    payload: big_payload,
                },
            },
        ],
        relations: vec![],
    })
    .unwrap();

    let inst = AuthorityInstance::new("budget-auth", "pharos.id/v1").unwrap();
    let mut auth = FixtureAuthority::with_explicit_withdrawals(inst.clone());
    auth.commit(vec![Change::Upsert(entry(1, "Harbor Beacon", vec![]))]);
    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&auth).unwrap();
    let g1 = lex.build_generation().unwrap();

    let provider = Bc1SourceProvider::new(&db, "bc1-b", "ns-b");
    let pop = AuthorizedSourcePopulation::new(
        "bc1-b",
        "ns-b",
        vec!["doc://small".into(), "doc://oversized".into()],
    );
    let mut ids = BTreeSet::new();
    ids.insert(IdentityRef::of(&inst, 1));

    // Oversized source triggers explicit incomplete marker + skips without silent truncation!
    let rev_res = occurrences_for_identities(
        &lex,
        &g1,
        &provider,
        &pop,
        &ids,
        &[&auth],
        &PermissiveSourceAccess,
        ReadPolicy::RequireCurrent,
        PopulationMode::SelectedPopulation,
        ReverseInterpretation::ObservedIdentity,
        &ScopeKey::default(),
        MultiSourceBudget::FROZEN,
        None,
        None,
    )
    .unwrap();
    assert!(!rev_res.complete_within_authorized_population);
    assert!(rev_res.incomplete_reasons.iter().any(|r| matches!(
        r,
        MultiSourceIncompleteReason::OversizedSource { resource_id, bytes }
        if resource_id == "doc://oversized" && *bytes == 70_000
    )));
    assert_eq!(rev_res.occurrences.len(), 1); // From doc://small

    // Pre-cancelled flag stops cleanly and reports Cancelled.
    let cancel = AtomicBool::new(true);
    let rev_cancel = occurrences_for_identities(
        &lex,
        &g1,
        &provider,
        &pop,
        &ids,
        &[&auth],
        &PermissiveSourceAccess,
        ReadPolicy::RequireCurrent,
        PopulationMode::SelectedPopulation,
        ReverseInterpretation::ObservedIdentity,
        &ScopeKey::default(),
        MultiSourceBudget::FROZEN,
        Some(&cancel),
        None,
    )
    .unwrap();
    assert!(!rev_cancel.complete_within_authorized_population);
    assert!(rev_cancel
        .incomplete_reasons
        .contains(&MultiSourceIncompleteReason::Cancelled));

    // ContinuationPin rejects incompatible profile/population/access resumption.
    let pin = ContinuationPin {
        population_digest: pop.population_digest(),
        generation_digest: g1.digest(),
        profile_digest: g1.profile_digest(),
        access_context_digest: PermissiveSourceAccess.context_digest(),
        interpretation: ReverseInterpretation::ObservedIdentity,
        population_mode: PopulationMode::SelectedPopulation,
        next_source_index: 1,
    };
    assert!(pin
        .validate_against(
            [0x55; 32],
            g1.digest(),
            g1.profile_digest(),
            PermissiveSourceAccess.context_digest(),
            ReverseInterpretation::ObservedIdentity,
            PopulationMode::SelectedPopulation,
        )
        .is_err());
}
