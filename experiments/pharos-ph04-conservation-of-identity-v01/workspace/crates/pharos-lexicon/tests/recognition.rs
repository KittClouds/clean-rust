//! PH-02 recognition behaviour: literal acquisition, association, eligibility, lexical authority,
//! identity resolution in selection, source coordinates, and bounded completion.

use dragonfly_alex::{EntityKind, Refusal, ScopeKey, SurfaceSource};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::{
    AcquisitionBudget, AuthorityEntry, AuthorityInstance, Change, Claim, Eligibility, Evidence,
    IdentityRef, IncompleteReason, LexicalProfile, LexiconError, Lifecycle, PharosLexicon,
    RecognitionError, ResolutionStatus, SelectionOutcome, SourceBinding, Suppression,
};
use pharos_lexicon::{Assertion, ChangeOutcome};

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

fn scoped(mut e: AuthorityEntry, world: &str) -> AuthorityEntry {
    e.scope = ScopeKey {
        world_id: Some(world.to_owned()),
        ..ScopeKey::default()
    };
    e
}

fn anywhere() -> ScopeKey {
    ScopeKey::default()
}

fn in_world(world: &str) -> ScopeKey {
    ScopeKey {
        world_id: Some(world.to_owned()),
        ..ScopeKey::default()
    }
}

fn lexicon(profile: LexicalProfile) -> PharosLexicon {
    PharosLexicon::new(profile).unwrap()
}

fn v2() -> PharosLexicon {
    lexicon(LexicalProfile::v2())
}

fn budget() -> AcquisitionBudget {
    AcquisitionBudget::FROZEN
}

fn acquire(lex: &PharosLexicon, text: &str, scope: &ScopeKey) -> Evidence {
    lex.acquire(text, scope, &SourceBinding::Unbound, budget())
        .unwrap()
}

fn spans_text(text: &str, span: (usize, usize)) -> &str {
    &text[span.0..span.1]
}

#[test]
fn rome_and_new_rome_are_both_acquired_and_leftmost_longest_selects_new_rome() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![
        Change::Upsert(entry(1, "Rome")),
        Change::Upsert(entry(2, "New Rome")),
    ]);
    let mut lex = v2();
    lex.register(&a).unwrap();
    lex.build_generation().unwrap();

    let text = "New Rome fell.";
    let ev = acquire(&lex, text, &anywhere());
    assert!(ev.is_complete());
    assert_eq!(
        ev.candidates.len(),
        2,
        "both literal occurrences are retained"
    );

    let sel = lex.select(&ev).unwrap();
    assert_eq!(sel.spans.len(), 1);
    assert_eq!(spans_text(text, sel.spans[0].source_span), "New Rome");
    assert!(matches!(
        &sel.spans[0].outcome,
        SelectionOutcome::Unique { identity, .. } if identity.local_id == 2
    ));
    assert!(sel
        .suppressed
        .iter()
        .any(|(c, why)| c.identity.local_id == 1 && matches!(why, Suppression::Overlapped { .. })));
}

#[test]
fn excluded_longer_candidate_does_not_erase_a_shorter_eligible_one() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![
        Change::Upsert(entry(1, "Rome")),
        Change::Upsert(scoped(entry(2, "New Rome"), "w1")),
    ]);
    let mut lex = v2();
    lex.register(&a).unwrap();
    lex.build_generation().unwrap();

    let text = "New Rome fell.";
    let ev = acquire(&lex, text, &in_world("w2"));
    let excluded: Vec<_> = ev
        .candidates
        .iter()
        .filter(|c| c.eligibility == Eligibility::ScopeExcluded)
        .collect();
    assert_eq!(
        excluded.len(),
        1,
        "the out-of-scope longer candidate is retained"
    );

    let sel = lex.select(&ev).unwrap();
    assert_eq!(sel.spans.len(), 1);
    assert_eq!(spans_text(text, sel.spans[0].source_span), "Rome");
    assert!(matches!(
        &sel.spans[0].outcome,
        SelectionOutcome::Unique { identity, .. } if identity.local_id == 1
    ));
    assert_eq!(sel.excluded.len(), 1);
}

#[test]
fn a_contained_literal_inside_a_larger_word_is_boundary_excluded() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![Change::Upsert(entry(1, "Rome"))]);
    let mut lex = v2();
    lex.register(&a).unwrap();
    lex.build_generation().unwrap();

    let ev = acquire(&lex, "Romeo met Rome.", &anywhere());
    assert_eq!(ev.candidates.len(), 2);
    let boundary: Vec<_> = ev
        .candidates
        .iter()
        .filter(|c| c.eligibility == Eligibility::BoundaryExcluded)
        .collect();
    assert_eq!(
        boundary.len(),
        1,
        "the literal inside Romeo is recognised and excluded"
    );
    let sel = lex.select(&ev).unwrap();
    assert_eq!(sel.spans.len(), 1);
    assert_eq!(sel.spans[0].canonical_span.0, "romeo met ".len());
}

#[test]
fn possessive_is_admitted_under_token_boundary_and_refused_under_strict_word() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![Change::Upsert(entry(1, "Rome"))]);

    let mut token = v2();
    token.register(&a).unwrap();
    token.build_generation().unwrap();
    let ev = acquire(&token, "Rome's walls", &anywhere());
    assert!(ev
        .candidates
        .iter()
        .all(|c| c.eligibility == Eligibility::Eligible));

    let strict_profile = LexicalProfile {
        boundary: pharos_lexicon::BoundaryPolicy::StrictWord,
        ..LexicalProfile::v2()
    };
    let mut strict = lexicon(strict_profile);
    strict.register(&a).unwrap();
    strict.build_generation().unwrap();
    let ev = acquire(&strict, "Rome's walls", &anywhere());
    assert_eq!(ev.candidates[0].eligibility, Eligibility::BoundaryExcluded);
}

#[test]
fn hyphenated_name_is_recognised_as_one_surface() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![Change::Upsert(entry(1, "Jean-Luc Picard"))]);
    let mut lex = v2();
    lex.register(&a).unwrap();
    lex.build_generation().unwrap();

    let text = "Jean-Luc Picard spoke; Jean Luc Picard did not.";
    let ev = acquire(&lex, text, &anywhere());
    assert_eq!(
        ev.candidates.len(),
        1,
        "only the hyphenated form is a literal occurrence"
    );
    assert_eq!(
        spans_text(text, ev.candidates[0].source_span),
        "Jean-Luc Picard"
    );
}

#[test]
fn source_coordinates_map_back_past_multibyte_text() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![Change::Upsert(entry(1, "Rome"))]);
    let mut lex = v2();
    lex.register(&a).unwrap();
    lex.build_generation().unwrap();

    let text = "Café Rome";
    let ev = acquire(&lex, text, &anywhere());
    assert_eq!(ev.candidates.len(), 1);
    assert_eq!(spans_text(text, ev.candidates[0].source_span), "Rome");
}

#[test]
fn curly_and_straight_apostrophes_share_one_surface_and_stay_ambiguous() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![Change::Upsert(entry(1, "Harbor\u{2019}s Light"))]);
    let mut b = FixtureAuthority::new(inst("coordinator-b"));
    b.commit(vec![Change::Upsert(entry(2, "Harbor's Light"))]);
    let mut lex = v2();
    lex.register(&a).unwrap();
    lex.register(&b).unwrap();
    lex.build_generation().unwrap();

    let text = "the harbor's light";
    let ev = acquire(&lex, text, &anywhere());
    assert_eq!(
        ev.candidates.len(),
        2,
        "both identities stay associated with the surface"
    );
    let sel = lex.select(&ev).unwrap();
    assert_eq!(sel.spans.len(), 1);
    match &sel.spans[0].outcome {
        SelectionOutcome::Ambiguous { identities, role } => {
            assert_eq!(identities.len(), 2);
            assert_eq!(*role, SurfaceSource::Canonical);
        }
        other => panic!("expected an explicit ambiguity, got {other:?}"),
    }
}

#[test]
fn derived_alias_loses_to_a_canonical_label_and_is_reported() {
    // Location auto-aliases use the first word (amendment: dragonfly-alex generate_auto_aliases).
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![Change::Upsert(entry(1, "Harbor"))]);
    let mut b = FixtureAuthority::new(inst("coordinator-b"));
    let mut beacon = entry(2, "Harbor Beacon");
    beacon.kind = Some(EntityKind::Location);
    b.commit(vec![Change::Upsert(beacon)]);
    let mut lex = v2();
    lex.register(&a).unwrap();
    lex.register(&b).unwrap();
    lex.build_generation().unwrap();

    let text = "We saw the harbor at dusk.";
    let ev = acquire(&lex, text, &anywhere());
    let derived = ev
        .candidates
        .iter()
        .find(|c| c.identity.local_id == 2)
        .expect("the derived alias is recognised");
    assert_eq!(derived.role, SurfaceSource::AutoAlias);

    let sel = lex.select(&ev).unwrap();
    assert!(matches!(
        &sel.spans[0].outcome,
        SelectionOutcome::Unique { identity, role: SurfaceSource::Canonical, .. } if identity.local_id == 1
    ));
    assert!(sel
        .suppressed
        .iter()
        .any(|(c, why)| c.identity.local_id == 2
            && matches!(
                why,
                Suppression::LexicalAuthority {
                    stronger: SurfaceSource::Canonical
                }
            )));
}

#[test]
fn same_local_id_in_two_authorities_is_two_candidates() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![Change::Upsert(entry(7, "Lantern Quay"))]);
    let mut b = FixtureAuthority::new(inst("coordinator-b"));
    b.commit(vec![Change::Upsert(entry(7, "Lantern Quay"))]);
    let mut lex = v2();
    lex.register(&a).unwrap();
    lex.register(&b).unwrap();
    lex.build_generation().unwrap();

    let ev = acquire(&lex, "lantern quay", &anywhere());
    let mut ids: Vec<_> = ev
        .candidates
        .iter()
        .map(|c| c.identity.authority.clone())
        .collect();
    ids.sort();
    assert_eq!(
        ids,
        vec!["coordinator-b".to_owned(), "registry-a".to_owned()]
    );
}

#[test]
fn folded_identity_reports_its_canonical_target() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    let mut folded = entry(1, "Old Name");
    folded.lifecycle = Lifecycle::Folded { into: 2 };
    a.commit(vec![
        Change::Upsert(folded),
        Change::Upsert(entry(2, "New Name")),
    ]);
    let mut lex = v2();
    lex.register(&a).unwrap();
    lex.build_generation().unwrap();

    let ev = acquire(&lex, "the old name", &anywhere());
    let sel = lex.select(&ev).unwrap();
    assert!(matches!(
        &sel.spans[0].outcome,
        SelectionOutcome::Unique {
            identity,
            status: ResolutionStatus::Folded { into },
            ..
        } if identity.local_id == 1 && into.local_id == 2
    ));
}

#[test]
fn fold_into_an_absent_target_blocks_selection() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    let mut folded = entry(1, "Old Name");
    folded.lifecycle = Lifecycle::Folded { into: 9 };
    a.commit(vec![Change::Upsert(folded)]);
    let mut lex = v2();
    lex.register(&a).unwrap();
    lex.build_generation().unwrap();

    let ev = acquire(&lex, "old name", &anywhere());
    let sel = lex.select(&ev).unwrap();
    assert!(matches!(
        &sel.spans[0].outcome,
        SelectionOutcome::Blocked {
            status: ResolutionStatus::DanglingTarget { .. },
            ..
        }
    ));
}

#[test]
fn conflicting_governed_claims_block_selection_instead_of_choosing() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![Change::Upsert(entry(1, "Subject Mill"))]);
    let mut lex = v2();
    lex.register(&a).unwrap();

    let mut b = FixtureAuthority::new(inst("coordinator-b"));
    b.commit(vec![
        Change::Govern(vec!["registry-a".to_owned()]),
        Change::Upsert(entry(2, "Other")),
        Change::Assert(Assertion {
            subject: IdentityRef::of(&inst("registry-a"), 1),
            claim: Claim::Fold {
                into: IdentityRef::of(&inst("coordinator-b"), 2),
            },
        }),
    ]);
    lex.register(&b).unwrap();
    lex.build_generation().unwrap();

    let ev = acquire(&lex, "subject mill", &anywhere());
    let sel = lex.select(&ev).unwrap();
    assert!(matches!(
        &sel.spans[0].outcome,
        SelectionOutcome::Blocked {
            status: ResolutionStatus::Conflicted { own_live: true, .. },
            ..
        }
    ));
}

#[test]
fn five_token_identity_is_refused_and_the_restriction_remains_in_force() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![Change::Upsert(entry(1, "Iron Gate Bridge Old Town"))]);
    let mut lex = v2();
    let report = lex.register(&a).unwrap();
    assert!(report.refusals.iter().any(|o| matches!(
        o,
        ChangeOutcome::SurfaceRefused {
            refusal: Refusal::TooManyTokens { tokens: 5 },
            ..
        }
    )));
    lex.build_generation().unwrap();
    let ev = acquire(&lex, "the iron gate bridge old town", &anywhere());
    assert!(
        ev.candidates.is_empty(),
        "S-9 is unresolved: the five-token phrase is not recognised"
    );
}

#[test]
fn four_token_technical_identifier_is_recognised() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![Change::Upsert(entry(1, "RFC 9110 HTTP Semantics"))]);
    let mut lex = v2();
    lex.register(&a).unwrap();
    lex.build_generation().unwrap();
    let text = "See RFC 9110 HTTP Semantics for detail.";
    let ev = acquire(&lex, text, &anywhere());
    assert_eq!(
        spans_text(text, ev.candidates[0].source_span),
        "RFC 9110 HTTP Semantics"
    );
}

#[test]
fn oversized_source_is_refused_not_truncated() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![Change::Upsert(entry(1, "Rome"))]);
    let mut lex = v2();
    lex.register(&a).unwrap();
    lex.build_generation().unwrap();
    let tiny = AcquisitionBudget {
        max_source_bytes: 4,
        ..AcquisitionBudget::FROZEN
    };
    let err = lex
        .acquire("Rome fell", &anywhere(), &SourceBinding::Unbound, tiny)
        .unwrap_err();
    assert!(matches!(
        err,
        LexiconError::Recognition(RecognitionError::SourceTooLarge { bytes: 9, max: 4 })
    ));
}

#[test]
fn bound_source_digest_is_verified_before_acquisition() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![Change::Upsert(entry(1, "Rome"))]);
    let mut lex = v2();
    lex.register(&a).unwrap();
    lex.build_generation().unwrap();

    let text = "Rome fell";
    let good = SourceBinding::Bound {
        resource: "mem://chapter-1".into(),
        revision: "r1".into(),
        content_digest: *blake3::hash(text.as_bytes()).as_bytes(),
    };
    let ev = lex.acquire(text, &anywhere(), &good, budget()).unwrap();
    assert_eq!(ev.binding, good);

    let bad = SourceBinding::Bound {
        resource: "mem://chapter-1".into(),
        revision: "r1".into(),
        content_digest: [0u8; 32],
    };
    assert!(matches!(
        lex.acquire(text, &anywhere(), &bad, budget()),
        Err(LexiconError::Recognition(
            RecognitionError::SourceDigestMismatch { .. }
        ))
    ));
}

#[test]
fn literal_bound_marks_the_evidence_incomplete_and_never_claims_absence() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![Change::Upsert(entry(1, "Rome"))]);
    let mut lex = v2();
    lex.register(&a).unwrap();
    lex.build_generation().unwrap();

    let small = AcquisitionBudget {
        max_literal_occurrences: 1,
        ..AcquisitionBudget::FROZEN
    };
    let ev = lex
        .acquire(
            "Rome, Rome, Rome",
            &anywhere(),
            &SourceBinding::Unbound,
            small,
        )
        .unwrap();
    assert_eq!(ev.completion, Some(IncompleteReason::LiteralOccurrences));
    assert_eq!(ev.occurrences, 1);
    let sel = lex.select(&ev).unwrap();
    assert!(
        !sel.complete,
        "selection over incomplete evidence is itself incomplete"
    );
}

#[test]
fn candidate_bound_stops_expansion_and_reports_it() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![
        Change::Upsert(entry(1, "Beacon")),
        Change::Upsert(entry(2, "Beacon Hill")),
    ]);
    let mut b = FixtureAuthority::new(inst("coordinator-b"));
    b.commit(vec![Change::Upsert(entry(3, "Beacon"))]);
    let mut lex = v2();
    lex.register(&a).unwrap();
    lex.register(&b).unwrap();
    lex.build_generation().unwrap();

    let tight = AcquisitionBudget {
        max_candidates: 1,
        ..AcquisitionBudget::FROZEN
    };
    let ev = lex
        .acquire("beacon", &anywhere(), &SourceBinding::Unbound, tight)
        .unwrap();
    assert_eq!(ev.candidates.len(), 1);
    assert_eq!(ev.completion, Some(IncompleteReason::Candidates));
}

#[test]
fn domain_diverse_entries_are_recognised_with_their_own_scope() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![
        Change::Upsert(entry(1, "Curie Lab Institute Archive")),
        Change::Upsert(entry(2, "Mount Olympus Observatory")),
        Change::Upsert(scoped(entry(3, "Varro"), "saga")),
    ]);
    let mut lex = v2();
    lex.register(&a).unwrap();
    lex.build_generation().unwrap();
    let text = "Records from Curie Lab Institute Archive and Mount Olympus Observatory.";
    let ev = acquire(&lex, text, &anywhere());
    let found: Vec<&str> = ev
        .candidates
        .iter()
        .map(|c| spans_text(text, c.source_span))
        .collect();
    assert_eq!(
        found,
        vec!["Curie Lab Institute Archive", "Mount Olympus Observatory"]
    );
    let varro = acquire(&lex, "Varro spoke", &anywhere());
    assert_eq!(varro.candidates[0].eligibility, Eligibility::ScopeExcluded);
}

#[test]
fn evidence_from_an_older_generation_stays_reproducible_and_is_not_selectable_now() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![Change::Upsert(entry(1, "Rome"))]);
    let mut lex = v2();
    lex.register(&a).unwrap();
    let gen1 = lex.build_generation().unwrap();
    let text = "Rome fell";
    let first = lex
        .recognise_in(&gen1, text, &anywhere(), &SourceBinding::Unbound, budget())
        .unwrap();

    a.commit(vec![Change::Upsert(entry(2, "Carthage"))]);
    lex.sync(&a).unwrap();
    let gen2 = lex.build_generation().unwrap();
    assert_ne!(gen1.digest(), gen2.digest());

    let again = lex
        .recognise_in(&gen1, text, &anywhere(), &SourceBinding::Unbound, budget())
        .unwrap();
    assert_eq!(
        first, again,
        "an immutable generation gives the same evidence"
    );
    assert!(matches!(
        lex.select(&first),
        Err(LexiconError::StaleGeneration)
    ));
}

#[test]
fn acquisition_refuses_when_the_mirror_has_moved_past_the_generation() {
    let mut a = FixtureAuthority::new(inst("registry-a"));
    a.commit(vec![Change::Upsert(entry(1, "Rome"))]);
    let mut lex = v2();
    lex.register(&a).unwrap();
    lex.build_generation().unwrap();
    a.commit(vec![Change::Upsert(entry(2, "Carthage"))]);
    lex.sync(&a).unwrap();
    assert!(matches!(
        lex.acquire("Rome", &anywhere(), &SourceBinding::Unbound, budget()),
        Err(LexiconError::StaleGeneration)
    ));
}
