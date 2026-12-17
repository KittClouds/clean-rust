//! PH-01 behavioural tests. Every test uses only the public surface, so the read-only authority
//! interface and the mutation path are exercised the way a consumer would use them.

use dragonfly_alex::{LexiconInput, Refusal, ScopeKey, SurfaceSource};
use dragonfly_chrysalis::{StoreError, StoreLimits};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::{
    Assertion, AssertionRefusal, AuthorityChangeSet, AuthorityEntry, AuthorityInstance, Change,
    ChangeOutcome, Claim, IdentityRef, LexicalProfile, LexiconError, Lifecycle, PharosLexicon,
    ResolutionStatus,
};

const NS: &str = "phoenix.registry.entity/v1";

fn inst(id: &str) -> AuthorityInstance {
    AuthorityInstance::new(id, NS).unwrap()
}

fn fixture(id: &str) -> FixtureAuthority {
    FixtureAuthority::new(inst(id))
}

fn live(local_id: u64, label: &str) -> AuthorityEntry {
    AuthorityEntry {
        local_id,
        label: label.to_owned(),
        aliases: Vec::new(),
        kind: None,
        scope: ScopeKey::default(),
        lifecycle: Lifecycle::Live,
    }
}

fn lexicon() -> PharosLexicon {
    PharosLexicon::new(LexicalProfile::v1()).unwrap()
}

fn anywhere() -> ScopeKey {
    ScopeKey::default()
}

#[test]
fn same_local_id_in_two_authorities_stays_two_identities() {
    let mut a = fixture("registry-a");
    a.commit(vec![Change::Upsert(live(7, "Lantern Quay"))]);
    let mut b = fixture("coordinator-b");
    b.commit(vec![Change::Upsert(live(7, "Lantern Quay"))]);

    let mut lex = lexicon();
    lex.register(&a).unwrap();
    lex.register(&b).unwrap();
    lex.build_generation().unwrap();

    let matches = lex
        .acquire_exact("the lantern quay opens", &anywhere())
        .unwrap();
    assert_eq!(matches.len(), 1, "one surface occurrence");
    let ids = &matches[0].identities;
    assert_eq!(
        ids.len(),
        2,
        "both authority-qualified identities are reported"
    );
    assert!(ids.contains(&IdentityRef::of(&inst("registry-a"), 7)));
    assert!(ids.contains(&IdentityRef::of(&inst("coordinator-b"), 7)));
}

#[test]
fn identical_authority_content_gives_identical_generation_digest() {
    let build = || {
        let mut a = fixture("registry-a");
        a.commit(vec![
            Change::Upsert(live(1, "Harbor Light")),
            Change::Upsert(live(2, "Glass Bridge")),
        ]);
        let mut lex = lexicon();
        lex.register(&a).unwrap();
        lex.build_generation().unwrap()
    };
    let first = build();
    let second = build();
    assert_eq!(first.digest(), second.digest());
    assert_eq!(first.publication(), second.publication());
}

#[test]
fn incremental_sync_reaches_the_same_generation_as_a_fresh_register() {
    // Fresh: both entries committed in two commits, then registered at revision 2.
    let mut fresh_authority = fixture("registry-a");
    fresh_authority.commit(vec![Change::Upsert(live(1, "Harbor Light"))]);
    fresh_authority.commit(vec![Change::Upsert(live(2, "Glass Bridge"))]);
    let mut fresh = lexicon();
    fresh.register(&fresh_authority).unwrap();
    let fresh_gen = fresh.build_generation().unwrap();

    // Incremental: register after the first commit, then consume the second through sync.
    let mut live_authority = fixture("registry-a");
    live_authority.commit(vec![Change::Upsert(live(1, "Harbor Light"))]);
    let mut incremental = lexicon();
    incremental.register(&live_authority).unwrap();
    incremental.build_generation().unwrap();
    live_authority.commit(vec![Change::Upsert(live(2, "Glass Bridge"))]);
    let report = incremental.sync(&live_authority).unwrap();
    assert_eq!(report.to_revision, 2);
    let inc_gen = incremental.build_generation().unwrap();

    assert_eq!(
        fresh_gen.chrysalis().bundle_digest(),
        inc_gen.chrysalis().bundle_digest(),
        "recognition bundles must not depend on the path taken"
    );
    assert_eq!(fresh_gen.digest(), inc_gen.digest());
    assert!(incremental.verify().ok());
}

#[test]
fn alias_beyond_the_profile_limit_is_reported_not_discarded() {
    let mut a = fixture("registry-a");
    let mut entry = live(1, "Anchor Stone");
    entry.aliases = (0..65).map(|i| format!("zeta{i:03}")).collect();
    a.commit(vec![Change::Upsert(entry)]);

    let mut lex = lexicon();
    let report = lex.register(&a).unwrap();
    assert!(report.refusals.iter().any(|o| matches!(
        o,
        ChangeOutcome::AliasRefused { alias, limit: 64, .. } if alias == "zeta064"
    )));
    lex.build_generation().unwrap();
    assert!(lex.acquire_exact("zeta063", &anywhere()).unwrap().len() == 1);
    assert!(lex
        .acquire_exact("zeta064", &anywhere())
        .unwrap()
        .is_empty());
}

#[test]
fn surface_over_256_bytes_is_refused_and_reported() {
    let mut a = fixture("registry-a");
    a.commit(vec![Change::Upsert(live(1, &"a".repeat(300)))]);
    let mut lex = lexicon();
    let report = lex.register(&a).unwrap();
    assert!(report.refusals.iter().any(|o| matches!(
        o,
        ChangeOutcome::SurfaceRefused {
            refusal: Refusal::TooLong { .. },
            ..
        }
    )));
}

#[test]
fn five_token_surface_is_refused_by_the_inherited_four_token_rule() {
    let mut a = fixture("registry-a");
    a.commit(vec![Change::Upsert(live(
        1,
        "alpha beta gamma delta epsilon",
    ))]);
    let mut lex = lexicon();
    let report = lex.register(&a).unwrap();
    assert!(report.refusals.iter().any(|o| matches!(
        o,
        ChangeOutcome::SurfaceRefused {
            refusal: Refusal::TooManyTokens { tokens: 5 },
            ..
        }
    )));
}

#[test]
fn folded_identity_reports_its_live_target() {
    let mut a = fixture("registry-a");
    let mut folded = live(1, "Old Name");
    folded.lifecycle = Lifecycle::Folded { into: 2 };
    a.commit(vec![
        Change::Upsert(folded),
        Change::Upsert(live(2, "New Name")),
    ]);
    let mut lex = lexicon();
    lex.register(&a).unwrap();
    let view = lex.resolution(&IdentityRef::of(&inst("registry-a"), 1));
    assert_eq!(
        view.status,
        ResolutionStatus::Folded {
            into: IdentityRef::of(&inst("registry-a"), 2)
        }
    );
}

#[test]
fn fold_into_a_withdrawn_target_is_dangling_not_live() {
    let mut a = fixture("registry-a");
    let mut folded = live(1, "Old Name");
    folded.lifecycle = Lifecycle::Folded { into: 2 };
    a.commit(vec![
        Change::Upsert(folded),
        Change::Upsert(live(2, "New Name")),
    ]);
    let mut lex = lexicon();
    lex.register(&a).unwrap();

    a.commit(vec![Change::Withdraw(2)]);
    lex.sync(&a).unwrap();
    let view = lex.resolution(&IdentityRef::of(&inst("registry-a"), 1));
    assert_eq!(
        view.status,
        ResolutionStatus::DanglingTarget {
            into: IdentityRef::of(&inst("registry-a"), 2)
        }
    );
}

#[test]
fn ungoverned_assertion_is_refused_and_reported() {
    let mut a = fixture("registry-a");
    a.commit(vec![Change::Upsert(live(1, "Subject"))]);
    let mut b = fixture("coordinator-b");
    b.commit(vec![
        Change::Upsert(live(2, "Other")),
        Change::Assert(Assertion {
            subject: IdentityRef::of(&inst("registry-a"), 1),
            claim: Claim::Fold {
                into: IdentityRef::of(&inst("coordinator-b"), 2),
            },
        }),
    ]);
    let mut lex = lexicon();
    lex.register(&a).unwrap();
    let report = lex.register(&b).unwrap();
    assert!(report.refusals.iter().any(|o| matches!(
        o,
        ChangeOutcome::AssertionRefused {
            reason: AssertionRefusal::UngovernedAuthority { .. },
            ..
        }
    )));
    let view = lex.resolution(&IdentityRef::of(&inst("registry-a"), 1));
    assert_eq!(
        view.status,
        ResolutionStatus::Live,
        "a refused claim has no effect"
    );
}

#[test]
fn governed_conflicting_claim_is_reported_and_not_chosen() {
    let mut a = fixture("registry-a");
    a.commit(vec![Change::Upsert(live(1, "Subject"))]);
    let mut lex = lexicon();
    lex.register(&a).unwrap();

    let mut b = fixture("coordinator-b");
    b.commit(vec![
        Change::Govern(vec!["registry-a".to_owned()]),
        Change::Upsert(live(2, "Other")),
        Change::Assert(Assertion {
            subject: IdentityRef::of(&inst("registry-a"), 1),
            claim: Claim::Fold {
                into: IdentityRef::of(&inst("coordinator-b"), 2),
            },
        }),
    ]);
    let report = lex.register(&b).unwrap();
    assert!(report.refusals.is_empty(), "governed assertion is accepted");

    let view = lex.resolution(&IdentityRef::of(&inst("registry-a"), 1));
    match &view.status {
        ResolutionStatus::Conflicted { targets, own_live } => {
            assert!(*own_live);
            assert_eq!(targets, &vec![IdentityRef::of(&inst("coordinator-b"), 2)]);
        }
        other => panic!("expected an explicit conflict, got {other:?}"),
    }
    assert_eq!(lex.conflicts().len(), 1);
}

#[test]
fn withdrawal_removes_recognition_and_is_reported() {
    let mut a = fixture("registry-a");
    a.commit(vec![Change::Upsert(live(1, "Vanishing Mill"))]);
    let mut lex = lexicon();
    lex.register(&a).unwrap();
    lex.build_generation().unwrap();
    assert_eq!(
        lex.acquire_exact("vanishing mill", &anywhere())
            .unwrap()
            .len(),
        1
    );

    a.commit(vec![Change::Withdraw(1)]);
    let report = lex.sync(&a).unwrap();
    assert!(report
        .outcomes
        .iter()
        .any(|o| matches!(o, ChangeOutcome::Withdrawn { .. })));
    lex.build_generation().unwrap();
    assert!(lex
        .acquire_exact("vanishing mill", &anywhere())
        .unwrap()
        .is_empty());
    assert_eq!(
        lex.resolution(&IdentityRef::of(&inst("registry-a"), 1))
            .status,
        ResolutionStatus::Absent
    );
}

#[test]
fn scope_only_change_is_classified_as_eligibility() {
    let mut a = fixture("registry-a");
    a.commit(vec![Change::Upsert(live(1, "Lantern"))]);
    let mut lex = lexicon();
    lex.register(&a).unwrap();

    let mut scoped = live(1, "Lantern");
    scoped.scope = ScopeKey {
        world_id: Some("w1".into()),
        ..ScopeKey::default()
    };
    a.commit(vec![Change::Upsert(scoped)]);
    let report = lex.sync(&a).unwrap();
    assert!(report
        .outcomes
        .iter()
        .any(|o| matches!(o, ChangeOutcome::Eligibility { .. })));
    assert!(!report
        .outcomes
        .iter()
        .any(|o| matches!(o, ChangeOutcome::Recognition { .. })));
}

#[test]
fn unchanged_upsert_is_redundant() {
    let mut a = fixture("registry-a");
    a.commit(vec![Change::Upsert(live(1, "Lantern"))]);
    let mut lex = lexicon();
    lex.register(&a).unwrap();
    a.commit(vec![Change::Upsert(live(1, "Lantern"))]);
    let report = lex.sync(&a).unwrap();
    assert_eq!(
        report.outcomes,
        vec![ChangeOutcome::Redundant {
            identity: IdentityRef::of(&inst("registry-a"), 1)
        }]
    );
}

#[test]
fn scope_filter_drops_out_of_scope_matches() {
    let mut a = fixture("registry-a");
    let mut scoped = live(1, "Lantern");
    scoped.scope = ScopeKey {
        world_id: Some("w1".into()),
        ..ScopeKey::default()
    };
    a.commit(vec![Change::Upsert(scoped)]);
    let mut lex = lexicon();
    lex.register(&a).unwrap();
    lex.build_generation().unwrap();

    let other = ScopeKey {
        world_id: Some("w2".into()),
        ..ScopeKey::default()
    };
    assert!(lex.acquire_exact("lantern", &other).unwrap().is_empty());
    let mine = ScopeKey {
        world_id: Some("w1".into()),
        ..ScopeKey::default()
    };
    assert_eq!(lex.acquire_exact("lantern", &mine).unwrap().len(), 1);
}

#[test]
fn store_key_limit_refuses_registration_without_partial_state() {
    let limits = StoreLimits {
        max_live_keys: 2,
        max_bulk_keys: 4,
    };
    let mut a = fixture("registry-a");
    a.commit(vec![
        Change::Upsert(live(1, "zebra")),
        Change::Upsert(live(2, "yak")),
        Change::Upsert(live(3, "walrus")),
    ]);
    let mut lex = PharosLexicon::with_store_limits(LexicalProfile::v1(), limits).unwrap();
    let err = lex.register(&a).unwrap_err();
    assert!(
        matches!(err, LexiconError::Store(StoreError::KeyLimit { .. })),
        "got {err}"
    );
    assert!(
        lex.revisions().is_empty(),
        "a refused registration leaves no authority behind"
    );
}

#[test]
fn failed_change_set_reports_partial_application_and_keeps_revision() {
    let limits = StoreLimits {
        max_live_keys: 2,
        max_bulk_keys: 4,
    };
    let mut a = fixture("registry-a");
    a.commit(vec![Change::Upsert(live(1, "zebra"))]);
    let mut lex = PharosLexicon::with_store_limits(LexicalProfile::v1(), limits).unwrap();
    lex.register(&a).unwrap();

    let set = AuthorityChangeSet {
        authority: "registry-a".to_owned(),
        from_revision: 1,
        to_revision: 2,
        changes: vec![
            Change::Upsert(live(2, "walrus")),
            Change::Upsert(live(3, "yak")),
        ],
    };
    let err = lex.apply_change_set(set).unwrap_err();
    match err {
        LexiconError::PartialApplication { applied, cause } => {
            assert_eq!(applied, 1);
            assert!(matches!(
                *cause,
                LexiconError::Store(StoreError::KeyLimit { .. })
            ));
        }
        other => panic!("expected partial application, got {other}"),
    }
    assert_eq!(
        lex.revisions()["registry-a"],
        1,
        "the revision does not advance on failure"
    );
}

#[test]
fn revision_gap_is_refused() {
    let mut a = fixture("registry-a");
    a.commit(vec![Change::Upsert(live(1, "Lantern"))]);
    let mut lex = lexicon();
    lex.register(&a).unwrap();
    let set = AuthorityChangeSet {
        authority: "registry-a".to_owned(),
        from_revision: 5,
        to_revision: 6,
        changes: Vec::new(),
    };
    assert!(matches!(
        lex.apply_change_set(set),
        Err(LexiconError::RevisionGap {
            expected: 1,
            got: 5,
            ..
        })
    ));
}

#[test]
fn authority_advance_without_surface_change_advances_pharos_only() {
    let mut a = fixture("registry-a");
    a.commit(vec![Change::Upsert(live(1, "Lantern"))]);
    let mut lex = lexicon();
    lex.register(&a).unwrap();
    let first = lex.build_generation().unwrap();

    a.commit(vec![Change::Govern(vec!["coordinator-b".to_owned()])]);
    lex.sync(&a).unwrap();
    let second = lex.build_generation().unwrap();

    assert_ne!(first.digest(), second.digest());
    assert_eq!(second.publication(), first.publication() + 1);
    assert_eq!(
        first.chrysalis().bundle_digest(),
        second.chrysalis().bundle_digest(),
        "recognition is unchanged, so the Chrysalis bundle is unchanged"
    );
    assert!(lex.verify().ok());
}

#[test]
fn rebuilding_unchanged_state_keeps_the_same_publication() {
    let mut a = fixture("registry-a");
    a.commit(vec![Change::Upsert(live(1, "Lantern"))]);
    let mut lex = lexicon();
    lex.register(&a).unwrap();
    let first = lex.build_generation().unwrap();
    let again = lex.build_generation().unwrap();
    assert_eq!(first.publication(), again.publication());
    assert_eq!(first.digest(), again.digest());
}

#[test]
fn acquisition_reports_the_surface_source() {
    let mut a = fixture("registry-a");
    let mut entry = live(1, "Harbor Light");
    entry.aliases = vec!["Lighthouse".to_owned()];
    a.commit(vec![Change::Upsert(entry)]);
    let mut lex = lexicon();
    lex.register(&a).unwrap();
    lex.build_generation().unwrap();
    let canonical = lex.acquire_exact("harbor light", &anywhere()).unwrap();
    assert_eq!(canonical[0].source, SurfaceSource::Canonical);
    let alias = lex.acquire_exact("lighthouse", &anywhere()).unwrap();
    assert_eq!(alias[0].source, SurfaceSource::Alias);
}

#[test]
fn verify_detects_a_store_written_around_the_mirror() {
    let mut a = fixture("registry-a");
    a.commit(vec![Change::Upsert(live(1, "Lantern"))]);
    let mut lex = lexicon();
    lex.register(&a).unwrap();
    lex.build_generation().unwrap();
    assert!(lex.verify().ok());

    lex.store_for_audit()
        .upsert(LexiconInput {
            entity_id: IdentityRef::of(&inst("registry-a"), 99).store_key(),
            label: "Rogue Entry".to_owned(),
            aliases: Vec::new(),
            kind: None,
            scope: ScopeKey::default(),
        })
        .unwrap();

    let report = lex.verify();
    assert!(!report.ok());
    let failed: Vec<&str> = report
        .checks
        .iter()
        .filter(|c| !c.passed)
        .map(|c| c.name)
        .collect();
    assert!(
        failed.contains(&"store-matches-mirror"),
        "failed checks: {failed:?}"
    );
}
