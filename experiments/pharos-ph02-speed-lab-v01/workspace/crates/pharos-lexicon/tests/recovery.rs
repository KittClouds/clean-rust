//! PH-02 partial-update recovery (amendment section 6), recognition-aware reuse, and equivalence of
//! resynchronised state with fresh construction.

use dragonfly_alex::ScopeKey;
use dragonfly_chrysalis::StoreLimits;
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::{
    AcquisitionBudget, AuthorityChangeSet, AuthorityEntry, AuthorityInstance, Change,
    IdentityAuthority, IdentityRef, LexicalProfile, LexiconError, Lifecycle, PharosLexicon,
    ResolutionStatus, SourceBinding,
};
use std::sync::Arc;

const NS: &str = "phoenix.registry.entity/v1";

fn inst(id: &str) -> AuthorityInstance {
    AuthorityInstance::new(id, NS).unwrap()
}

fn entry(local_id: u64, label: &str) -> AuthorityEntry {
    AuthorityEntry {
        local_id,
        label: label.to_owned(),
        aliases: Vec::new(),
        kind: None,
        scope: ScopeKey::default(),
        lifecycle: Lifecycle::Live,
    }
}

fn anywhere() -> ScopeKey {
    ScopeKey::default()
}

fn budget() -> AcquisitionBudget {
    AcquisitionBudget::FROZEN
}

/// At most three live keys: small enough to force a refusal, large enough for the owner's end state.
fn tight_lexicon() -> PharosLexicon {
    PharosLexicon::with_store_limits(
        LexicalProfile::v2(),
        StoreLimits {
            max_live_keys: 3,
            max_bulk_keys: 4,
        },
    )
    .unwrap()
}

fn unbounded_lexicon() -> PharosLexicon {
    PharosLexicon::new(LexicalProfile::v2()).unwrap()
}

/// Pharos holds `zebra` and `yak`. The owner moves to `yak`, `walrus` and `kiwi`. The change set
/// applies `walrus`, then refuses `kiwi` at the bound, so it stops with one change applied.
fn partially_applied() -> (PharosLexicon, FixtureAuthority) {
    let mut owner = FixtureAuthority::new(inst("registry-a"));
    owner.commit(vec![
        Change::Upsert(entry(1, "zebra")),
        Change::Upsert(entry(2, "yak")),
    ]);
    let mut lex = tight_lexicon();
    lex.register(&owner).unwrap();
    lex.build_generation().unwrap();

    owner.commit(vec![
        Change::Upsert(entry(3, "walrus")),
        Change::Upsert(entry(4, "kiwi")),
        Change::Withdraw(1),
    ]);
    let set = owner.changes_since(1).unwrap();
    let err = lex.apply_change_set(set).unwrap_err();
    assert!(
        matches!(err, LexiconError::PartialApplication { applied: 1, .. }),
        "got {err}"
    );
    (lex, owner)
}

#[test]
fn partial_application_quarantines_the_authority_and_refuses_publication() {
    let (mut lex, _owner) = partially_applied();
    assert_eq!(lex.quarantined(), vec!["registry-a".to_owned()]);
    let q = lex.quarantine_of("registry-a").unwrap();
    assert_eq!(q.from_revision, 1);
    assert_eq!(q.failed_position, 1);
    assert!(matches!(
        lex.build_generation(),
        Err(LexiconError::Quarantined { .. })
    ));
    let report = lex.verify();
    assert!(!report.ok());
    assert!(report
        .checks
        .iter()
        .any(|c| c.name == "authorities-coherent" && !c.passed));
}

#[test]
fn a_quarantined_authority_refuses_replay_of_the_same_change_set() {
    let (mut lex, owner) = partially_applied();
    let set = owner.changes_since(1).unwrap();
    assert!(matches!(
        lex.apply_change_set(set),
        Err(LexiconError::Quarantined { .. })
    ));
}

#[test]
fn a_generation_published_before_the_failure_stays_immutable() {
    let mut owner = FixtureAuthority::new(inst("registry-a"));
    owner.commit(vec![
        Change::Upsert(entry(1, "zebra")),
        Change::Upsert(entry(2, "yak")),
    ]);
    let mut lex = tight_lexicon();
    lex.register(&owner).unwrap();
    let gen1 = lex.build_generation().unwrap();
    let text = "zebra and yak";
    let pre = lex
        .recognise_in(&gen1, text, &anywhere(), &SourceBinding::Unbound, budget())
        .unwrap();

    owner.commit(vec![
        Change::Upsert(entry(3, "walrus")),
        Change::Upsert(entry(4, "kiwi")),
        Change::Withdraw(1),
    ]);
    let _ = lex.apply_change_set(owner.changes_since(1).unwrap());

    let post = lex
        .recognise_in(&gen1, text, &anywhere(), &SourceBinding::Unbound, budget())
        .unwrap();
    assert_eq!(
        pre, post,
        "the published generation still describes its own pins"
    );
    assert!(matches!(
        lex.acquire("zebra", &anywhere(), &SourceBinding::Unbound, budget()),
        Err(LexiconError::Quarantined { .. })
    ));
}

#[test]
fn full_resynchronisation_restores_coherence_and_matches_fresh_construction() {
    let (mut lex, owner) = partially_applied();
    lex.resynchronise(&owner).unwrap();
    assert!(lex.quarantined().is_empty());
    let resynced = lex.build_generation().unwrap();
    assert!(lex.verify().ok(), "verify passes after resynchronisation");

    let mut fresh = tight_lexicon();
    fresh.register(&owner).unwrap();
    let fresh_gen = fresh.build_generation().unwrap();

    let text = "yak, walrus and kiwi; zebra is gone";
    let a = lex
        .recognise_in(
            &resynced,
            text,
            &anywhere(),
            &SourceBinding::Unbound,
            budget(),
        )
        .unwrap();
    let b = fresh
        .recognise_in(
            &fresh_gen,
            text,
            &anywhere(),
            &SourceBinding::Unbound,
            budget(),
        )
        .unwrap();
    let strip = |ev: &pharos_lexicon::Evidence| {
        ev.candidates
            .iter()
            .map(|c| {
                (
                    c.identity.clone(),
                    c.canonical_span,
                    c.source_span,
                    c.role,
                    c.eligibility,
                )
            })
            .collect::<Vec<_>>()
    };
    assert_eq!(
        strip(&a),
        strip(&b),
        "resynchronised and fresh recognition agree"
    );
    assert_eq!(a.candidates.len(), 3);
}

#[test]
fn partial_governance_change_is_restored_by_resynchronisation() {
    let mut owner = FixtureAuthority::new(inst("coordinator-b"));
    owner.commit(vec![Change::Upsert(entry(1, "beta"))]);
    let mut lex = tight_lexicon();
    lex.register(&owner).unwrap();
    lex.build_generation().unwrap();

    // Governance applies, then the second insert exceeds the bound.
    let set = AuthorityChangeSet {
        authority: "coordinator-b".to_owned(),
        from_revision: 1,
        to_revision: 2,
        changes: vec![
            Change::Govern(vec!["registry-a".to_owned()]),
            Change::Upsert(entry(2, "gamma")),
            Change::Upsert(entry(3, "delta")),
            Change::Upsert(entry(4, "epsilon")),
        ],
    };
    assert!(lex.apply_change_set(set).is_err());
    assert_eq!(lex.quarantined(), vec!["coordinator-b".to_owned()]);

    let mut owner_after = FixtureAuthority::new(inst("coordinator-b"));
    owner_after.commit(vec![
        Change::Govern(vec!["registry-a".to_owned()]),
        Change::Upsert(entry(1, "beta")),
        Change::Upsert(entry(2, "gamma")),
    ]);
    lex.resynchronise(&owner_after).unwrap();
    assert!(lex.quarantined().is_empty());
    lex.build_generation().unwrap();
    assert!(lex.verify().ok());
}

#[test]
fn partial_identity_claim_is_restored_by_resynchronisation() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![Change::Upsert(entry(1, "subject"))]);
    let mut lex = tight_lexicon();
    lex.register(&a).unwrap();

    let mut b = FixtureAuthority::new(inst("coordinator-b"));
    b.commit(vec![
        Change::Govern(vec!["registry-a".to_owned()]),
        Change::Upsert(entry(2, "other")),
    ]);
    lex.register(&b).unwrap();
    lex.build_generation().unwrap();

    // The claim applies, then the third insert exceeds the bound.
    let set = AuthorityChangeSet {
        authority: "coordinator-b".to_owned(),
        from_revision: 1,
        to_revision: 2,
        changes: vec![
            Change::Assert(pharos_lexicon::Assertion {
                subject: IdentityRef::of(&inst("registry-a"), 1),
                claim: pharos_lexicon::Claim::Fold {
                    into: IdentityRef::of(&inst("coordinator-b"), 2),
                },
            }),
            Change::Upsert(entry(3, "third")),
            Change::Upsert(entry(4, "fourth")),
        ],
    };
    assert!(lex.apply_change_set(set).is_err());
    assert_eq!(lex.quarantined(), vec!["coordinator-b".to_owned()]);
    let view = lex.resolution(&IdentityRef::of(&inst("registry-a"), 1));
    assert!(matches!(view.status, ResolutionStatus::Conflicted { .. }));

    let mut owner_b = FixtureAuthority::new(inst("coordinator-b"));
    owner_b.commit(vec![
        Change::Govern(vec!["registry-a".to_owned()]),
        Change::Upsert(entry(2, "other")),
    ]);
    lex.resynchronise(&owner_b).unwrap();
    assert!(lex.quarantined().is_empty());
    let view = lex.resolution(&IdentityRef::of(&inst("registry-a"), 1));
    assert_eq!(view.status, ResolutionStatus::Live);
    lex.build_generation().unwrap();
    assert!(lex.verify().ok());
}

#[test]
fn withdrawal_followed_by_a_refused_insert_is_recovered_by_resynchronisation() {
    let mut owner = FixtureAuthority::new(inst("registry-a"));
    owner.commit(vec![
        Change::Upsert(entry(1, "zebra")),
        Change::Upsert(entry(2, "yak")),
    ]);
    let mut lex = tight_lexicon();
    lex.register(&owner).unwrap();
    lex.build_generation().unwrap();

    let set = AuthorityChangeSet {
        authority: "registry-a".to_owned(),
        from_revision: 1,
        to_revision: 2,
        changes: vec![
            Change::Withdraw(1),
            Change::Upsert(entry(3, "walrus")),
            Change::Upsert(entry(4, "kiwi")),
            Change::Upsert(entry(5, "lynx")),
        ],
    };
    let err = lex.apply_change_set(set).unwrap_err();
    // Withdrawal (zebra), then walrus and kiwi: three applied, the fourth change (lynx) refused.
    assert!(
        matches!(err, LexiconError::PartialApplication { applied: 3, .. }),
        "got {err}"
    );
    // Withdrawal and the first insert applied; the store and mirror still agree.
    let report = lex.verify();
    assert!(report
        .checks
        .iter()
        .any(|c| c.name == "store-matches-mirror" && c.passed));

    let mut owner_after = FixtureAuthority::new(inst("registry-a"));
    owner_after.commit(vec![
        Change::Upsert(entry(2, "yak")),
        Change::Upsert(entry(3, "walrus")),
    ]);
    lex.resynchronise(&owner_after).unwrap();
    lex.build_generation().unwrap();
    assert!(lex.verify().ok());
}

#[test]
fn scope_only_change_reuses_the_automaton() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![
        Change::Upsert(entry(1, "Rome")),
        Change::Upsert(entry(2, "Carthage")),
    ]);
    let mut lex = unbounded_lexicon();
    lex.register(&a).unwrap();
    let g1 = lex.build_generation().unwrap();

    let mut moved = entry(1, "Rome");
    moved.scope = ScopeKey {
        world_id: Some("w1".into()),
        ..ScopeKey::default()
    };
    a.commit(vec![Change::Upsert(moved)]);
    lex.sync(&a).unwrap();
    let g2 = lex.build_generation().unwrap();
    assert!(
        g2.chrysalis().automaton_reused(),
        "scope-only change keeps the literal geometry"
    );
    assert_ne!(
        g1.digest(),
        g2.digest(),
        "the generation identity still changes"
    );
}

#[test]
fn metadata_only_change_does_not_republish_recognition() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![Change::Upsert(entry(1, "Rome"))]);
    let mut lex = unbounded_lexicon();
    lex.register(&a).unwrap();
    let g1 = lex.build_generation().unwrap();
    a.commit(vec![Change::Govern(vec!["coordinator-b".to_owned()])]);
    lex.sync(&a).unwrap();
    let g2 = lex.build_generation().unwrap();
    // The recognition bundle is redundant, so the published Chrysalis generation is retained.
    assert!(Arc::ptr_eq(g1.chrysalis(), g2.chrysalis()));
    assert_ne!(
        g1.digest(),
        g2.digest(),
        "the Pharos generation identity still changes"
    );
}

#[test]
fn recognition_relevant_change_recompiles() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![Change::Upsert(entry(1, "Rome"))]);
    let mut lex = unbounded_lexicon();
    lex.register(&a).unwrap();
    lex.build_generation().unwrap();
    a.commit(vec![Change::Upsert(entry(2, "Carthage"))]);
    lex.sync(&a).unwrap();
    let g2 = lex.build_generation().unwrap();
    assert!(!g2.chrysalis().automaton_reused());
}

#[test]
fn unchanged_snapshot_rebuilds_to_the_same_digest() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![
        Change::Upsert(entry(1, "Rome")),
        Change::Upsert(entry(2, "Carthage")),
    ]);
    let mut lex = unbounded_lexicon();
    lex.register(&a).unwrap();
    let g1 = lex.build_generation().unwrap();
    let g2 = lex.build_generation().unwrap();
    assert_eq!(g1.digest(), g2.digest());
    assert_eq!(g1.publication(), g2.publication());
}

#[test]
fn failed_resynchronisation_leaves_lexicon_and_quarantine_unchanged() {
    let (mut lex, mut owner) = partially_applied();
    let prior_quarantine = lex.quarantine_of("registry-a").unwrap();
    let prior_revisions = lex.revisions();

    // Push the owner past tight_lexicon's 3-key store bound so reloading its snapshot must fail.
    owner.commit(vec![Change::Upsert(entry(5, "lynx"))]);
    assert!(lex.resynchronise(&owner).is_err());

    assert_eq!(lex.revisions(), prior_revisions);
    assert_eq!(lex.quarantined(), vec!["registry-a".to_owned()]);
    assert_eq!(lex.quarantine_of("registry-a"), Some(prior_quarantine));
    let report = lex.verify();
    assert!(report
        .checks
        .iter()
        .any(|c| c.name == "store-matches-mirror" && c.passed));
}
