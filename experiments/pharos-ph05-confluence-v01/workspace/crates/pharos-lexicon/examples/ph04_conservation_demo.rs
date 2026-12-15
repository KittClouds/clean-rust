//! PH-04K Sec 48: Coherent 11-step native Conservation of Identity demonstration.

use dragonfly_alex::ScopeKey;
use memory_ascent_bc1_03::{
    ChangeSet, Database, RelationInput, RelationKind, ResourceMutation, RevisionInput, RevisionRef,
};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::{
    acquire_conserved_in_source, occurrences_for_identities, AcquisitionBudget, AuthorityEntry,
    AuthorityInstance, AuthorizedSourcePopulation, Bc1SourceProvider, CanonicalResolution, Change,
    ConservationError, ControlledAccessContext, IdentityLifecycleState, IdentityRef,
    LexicalProfile, Lifecycle, MultiSourceBudget, PermissiveSourceAccess, PharosLexicon,
    PopulationMode, ReadPolicy, ReverseInterpretation,
};
use std::collections::{BTreeMap, BTreeSet};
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

fn main() {
    // 1. Register identities through an explicit fixture authority.
    let inst = AuthorityInstance::new("demo-auth", "pharos.demo/v1").unwrap();
    let mut auth = FixtureAuthority::with_explicit_withdrawals(inst.clone());
    auth.commit(vec![
        Change::Upsert(entry(1, "New Harbor", vec![])),
        Change::Upsert(entry(2, "Old Harbor", vec![])),
    ]);
    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&auth).unwrap();
    let g1 = lex.build_generation().unwrap();

    // 2. Create source material through an isolated external BC1 test consumer.
    let dir = tempdir().unwrap();
    let mut db = Database::open(dir.path().join("demo_bc1.sqlite")).unwrap();
    db.apply_change(&ChangeSet {
        commit_id: "demo-c1".into(),
        idempotency_key: "demo-ik1".into(),
        resources: vec![
            ResourceMutation {
                resource_id: "doc://harbor-log".into(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: "harbor-r1".into(),
                    format_id: "text/utf-8".into(),
                    schema_id: "ph04/demo/v1".into(),
                    payload: b"Old Harbor docked beside New Harbor.".to_vec(),
                },
            },
            ResourceMutation {
                resource_id: "doc://sealed-log".into(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: "sealed-r1".into(),
                    format_id: "text/utf-8".into(),
                    schema_id: "ph04/demo/v1".into(),
                    payload: b"Old Harbor classified note.".to_vec(),
                },
            },
        ],
        relations: vec![],
    })
    .unwrap();
    let provider = Bc1SourceProvider::new(&db, "demo-store", "demo-ns");

    // 3. Acquire source-to-identity evidence.
    let fwd = acquire_conserved_in_source(
        &lex,
        &g1,
        &provider,
        &RevisionRef::new("doc://harbor-log", "harbor-r1"),
        &[&auth],
        &PermissiveSourceAccess,
        ReadPolicy::RequireCurrent,
        PopulationMode::SelectedPopulation,
        ReverseInterpretation::ObservedIdentity,
        &ScopeKey::default(),
        AcquisitionBudget::FROZEN,
    )
    .unwrap();
    assert_eq!(fwd.occurrences.len(), 2);

    // 4. Acquire matching identity-to-source evidence.
    let pop =
        AuthorizedSourcePopulation::new("demo-store", "demo-ns", vec!["doc://harbor-log".into()]);
    let rev = occurrences_for_identities(
        &lex,
        &g1,
        &provider,
        &pop,
        &BTreeSet::from([IdentityRef::of(&inst, 1), IdentityRef::of(&inst, 2)]),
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
    let fwd_keys: BTreeSet<_> = fwd
        .occurrences
        .iter()
        .map(|o| o.equivalence_key())
        .collect();
    let rev_keys: BTreeSet<_> = rev
        .occurrences
        .iter()
        .map(|o| o.equivalence_key())
        .collect();
    assert_eq!(fwd_keys, rev_keys);

    // 5. Supersede a source revision.
    db.apply_change(&ChangeSet {
        commit_id: "demo-c2".into(),
        idempotency_key: "demo-ik2".into(),
        resources: vec![ResourceMutation {
            resource_id: "doc://harbor-log".into(),
            expected_current: Some(RevisionRef::new("doc://harbor-log", "harbor-r1")),
            revision: RevisionInput {
                revision_id: "harbor-r2".into(),
                format_id: "text/utf-8".into(),
                schema_id: "ph04/demo/v1".into(),
                payload: b"New Harbor alone at pier.".to_vec(),
            },
        }],
        relations: vec![RelationInput {
            relation_id: "sup-1".into(),
            kind: RelationKind::Supersedes,
            from: RevisionRef::new("doc://harbor-log", "harbor-r2"),
            to: RevisionRef::new("doc://harbor-log", "harbor-r1"),
        }],
    })
    .unwrap();

    // 6. Distinguish historical and current evidence.
    let provider2 = Bc1SourceProvider::new(&db, "demo-store", "demo-ns");
    assert!(matches!(
        acquire_conserved_in_source(
            &lex,
            &g1,
            &provider2,
            &RevisionRef::new("doc://harbor-log", "harbor-r1"),
            &[&auth],
            &PermissiveSourceAccess,
            ReadPolicy::RequireCurrent,
            PopulationMode::SelectedPopulation,
            ReverseInterpretation::ObservedIdentity,
            &ScopeKey::default(),
            AcquisitionBudget::FROZEN,
        ),
        Err(ConservationError::NotCurrent(_))
    ));
    let hist = acquire_conserved_in_source(
        &lex,
        &g1,
        &provider2,
        &RevisionRef::new("doc://harbor-log", "harbor-r1"),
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

    // 7. Apply an authoritative merge (2 Old Harbor -> 1 New Harbor) & 8. Preserve original observed identity!
    auth.commit(vec![Change::Upsert(AuthorityEntry {
        local_id: 2,
        label: "Old Harbor".into(),
        aliases: vec![],
        kind: None,
        scope: ScopeKey::default(),
        lifecycle: Lifecycle::Folded { into: 1 },
    })]);
    lex.sync(&auth).unwrap();
    let g2 = lex.build_generation().unwrap();
    let hist_merged = acquire_conserved_in_source(
        &lex,
        &g2,
        &provider2,
        &RevisionRef::new("doc://harbor-log", "harbor-r1"),
        &[&auth],
        &PermissiveSourceAccess,
        ReadPolicy::AllowHistorical,
        PopulationMode::SelectedPopulation,
        ReverseInterpretation::CanonicalIdentity,
        &ScopeKey::default(),
        AcquisitionBudget::FROZEN,
    )
    .unwrap();
    let old_occ = hist_merged
        .occurrences
        .iter()
        .find(|o| o.observed_identity.local_id == 2)
        .unwrap();
    assert_eq!(old_occ.observed_identity.local_id, 2);
    assert_eq!(old_occ.canonical_identity.as_ref().unwrap().local_id, 1);

    // 9. Withdraw the surviving identity (#1): #2 must become Blocked(Dangling(TargetWithdrawn)), NOT resurrected!
    auth.commit(vec![Change::Withdraw(1)]);
    lex.sync(&auth).unwrap();
    let _g3 = lex.build_generation().unwrap();
    let mut amap = BTreeMap::new();
    amap.insert(
        "demo-auth".into(),
        &auth as &dyn pharos_lexicon::IdentityAuthority,
    );
    assert!(matches!(
        lex.resolve_canonical_identity(&IdentityRef::of(&inst, 2), 8, &amap),
        CanonicalResolution::Blocked {
            state: IdentityLifecycleState::Dangling { .. },
            ..
        }
    ));

    // 10. Refuse an inaccessible source before reading bytes.
    let mut access = ControlledAccessContext::new("demo-restricted");
    access.denied_resources.insert("doc://sealed-log".into());
    assert!(matches!(
        acquire_conserved_in_source(
            &lex,
            &g2,
            &provider2,
            &RevisionRef::new("doc://sealed-log", "sealed-r1"),
            &[&auth],
            &access,
            ReadPolicy::AllowHistorical,
            PopulationMode::SelectedPopulation,
            ReverseInterpretation::ObservedIdentity,
            &ScopeKey::default(),
            AcquisitionBudget::FROZEN,
        ),
        Err(ConservationError::PermissionDenied { .. })
    ));

    // 11. Recover from a controlled lifecycle interruption via resynchronise + verify integrity.
    lex.resynchronise(&auth).unwrap();
    let _g4 = lex.build_generation().unwrap();
    assert!(lex.verify().ok());

    println!("All 11 PH-04 Conservation of Identity consumer demonstrations passed cleanly.");
}
