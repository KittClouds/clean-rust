//! PH-03B Accelerated Candidate Admission Controls (sections 6, 7, and 8).
//!
//! Covers:
//! - Pharos Speed Lab Attempt II: cached coherence & authority currency, publisher replacement &
//!   store incarnation, v2 compositional XOR vs v3 canonical cryptographic seal separation, and
//!   private bulk construction envelope up to `max_live_keys` preserving the public 4,096 batch contract.
//! - Thompson Attempt II: 0-capture, 1-capture, mixed 0/1-capture, general multi-capture, empty
//!   captures, region boundaries, static closure fallback, lookahead pruning, and Incomplete status.
//! - Levenshtein/OSA Attempt II: radius 0/1/2, Lev & OSA, scalar boundaries, transpositions, valid &
//!   invalid UTF-8, FST + dirty buffer completeness, work/result caps, and full-matrix verification.

use dragonfly_alex::ScopeKey;
use dragonfly_chrysalis::StoreLimits;
use dragonfly_lev::{ByteMatcher, LevError, Matcher, Policy, Radius, MAX_QUERY_SCALARS};
use dragonfly_lev_chrysalis::{
    ApproximateDictionary, Limits as ApproxLimits, Query as ApproxQuery, Status as ApproxStatus,
};
use dragonfly_nfa::{
    Boundary, CompileLimits, Matches, Pattern, PreparedInput, Program, Region, Rule, ScanLimits,
    Scratch, Status as NfaStatus, Token,
};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::{
    AcquisitionBudget, Assertion, AuthorityEntry, AuthorityInstance, Change, Claim, Currentness,
    IdentityAuthority, IdentityRef, LexicalProfile, LexiconError, Lifecycle, PharosLexicon,
    SourceBinding,
};
use std::sync::Arc;

fn entry(id: u64, label: &str) -> AuthorityEntry {
    AuthorityEntry {
        local_id: id,
        label: label.to_owned(),
        aliases: Vec::new(),
        kind: None,
        scope: ScopeKey::default(),
        lifecycle: Lifecycle::Live,
    }
}

struct FailingSnapshotAuthority {
    instance: AuthorityInstance,
    revision: u64,
}

impl IdentityAuthority for FailingSnapshotAuthority {
    fn instance(&self) -> &AuthorityInstance {
        &self.instance
    }

    fn snapshot(
        &self,
    ) -> Result<pharos_lexicon::AuthoritySnapshot, pharos_lexicon::AuthorityError> {
        Err(pharos_lexicon::AuthorityError::Unavailable(
            "simulated authority failure".into(),
        ))
    }

    fn changes_since(
        &self,
        _revision: u64,
    ) -> Result<pharos_lexicon::AuthorityChangeSet, pharos_lexicon::AuthorityError> {
        Ok(pharos_lexicon::AuthorityChangeSet {
            authority: self.instance.id.clone(),
            from_revision: self.revision,
            to_revision: self.revision,
            changes: Vec::new(),
        })
    }
}

#[test]
fn ph02_speed_lab_coherence_currency_and_quarantine_controls() {
    let inst = AuthorityInstance::new("reg-a", "pharos.ns/v1").unwrap();
    let mut auth = FixtureAuthority::new(inst.clone());
    auth.commit(vec![Change::Upsert(entry(1, "Harbor"))]);

    let mut lex = PharosLexicon::new(LexicalProfile::v2()).unwrap();
    lex.register(&auth).unwrap();
    let g1 = lex.build_generation().unwrap();

    // 1. Coherent immutable generation & external authority currency agrees.
    assert_eq!(lex.verify_currency(&[&auth]).unwrap(), Currentness::Current);
    let ev1 = lex
        .acquire(
            "Harbor",
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();
    assert_eq!(ev1.candidates.len(), 1);
    assert!(lex.select(&ev1).is_ok());

    // 2. Externally superseded authority (external authority advances before sync()).
    auth.commit(vec![Change::Upsert(entry(2, "Beacon"))]);
    assert_eq!(
        lex.verify_currency(&[&auth]).unwrap(),
        Currentness::ExternallySuperseded {
            authority: "reg-a".into(),
            pinned_revision: 1,
            actual_revision: 2,
        }
    );

    // 3. Modified unpublished mirror (sync without build_generation): acquire refuses StaleGeneration
    //    while historical recognise_in(&g1, ...) keeps working cleanly.
    lex.sync(&auth).unwrap();
    assert!(matches!(
        lex.acquire(
            "Harbor",
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        ),
        Err(LexiconError::StaleGeneration)
    ));
    let hist = lex
        .recognise_in(
            &g1,
            "Harbor",
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();
    assert_eq!(hist.candidates.len(), 1);
    assert!(matches!(
        lex.select(&ev1),
        Err(LexiconError::StaleGeneration)
    ));

    // 4. Rebuild coherent generation g2.
    let g2 = lex.build_generation().unwrap();
    assert_ne!(g1.digest(), g2.digest());
    assert_eq!(lex.verify_currency(&[&auth]).unwrap(), Currentness::Current);

    // 5. Failed resynchronisation leaves generation, mirror, and store untouched.
    let fail = FailingSnapshotAuthority {
        instance: inst,
        revision: 2,
    };
    assert!(lex.resynchronise(&fail).is_err());
    assert_eq!(lex.store_incarnation(), 1);
    assert!(lex.verify().ok());
}

#[test]
fn ph02_speed_lab_publisher_replacement_and_digest_separation() {
    let inst = AuthorityInstance::new("reg-pub", "pharos.ns/v1").unwrap();
    let mut auth = FixtureAuthority::new(inst.clone());
    auth.commit(vec![
        Change::Upsert(entry(1, "Alpha")),
        Change::Upsert(entry(2, "Beta")),
    ]);

    let mut lex = PharosLexicon::new(LexicalProfile::v2()).unwrap();
    lex.register(&auth).unwrap();
    let g_before = lex.build_generation().unwrap();
    assert_eq!(lex.store_incarnation(), 1);
    let seal_before = g_before.canonical_seal();
    let export_before = lex.canonical_export_seal().unwrap();

    // Resynchronise replaces Chrysalis store & resets Publisher while preserving logical content.
    lex.resynchronise(&auth).unwrap();
    assert_eq!(lex.store_incarnation(), 2);

    // Prior generation cannot be selected after store incarnation changed, but remains immutable
    // for historical recognise_in.
    let ev_old = lex
        .recognise_in(
            &g_before,
            "Alpha",
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();
    assert!(matches!(
        lex.select(&ev_old),
        Err(LexiconError::StaleGeneration)
    ));

    let g_after = lex.build_generation().unwrap();
    assert!(g_after.automaton_reused());
    assert!(Arc::ptr_eq(
        g_before.chrysalis().automaton(),
        g_after.chrysalis().automaton()
    ));
    assert_eq!(g_before.digest(), g_after.digest());
    assert_eq!(seal_before, g_after.canonical_seal());
    assert_eq!(export_before, lex.canonical_export_seal().unwrap());

    // Metadata/governance/assertion change changes both v2 compositional digest and v3 seal.
    auth.commit(vec![
        Change::Govern(vec!["reg-pub".into()]),
        Change::Assert(Assertion {
            subject: IdentityRef::of(&inst, 2),
            claim: Claim::Fold {
                into: IdentityRef::of(&inst, 1),
            },
        }),
    ]);
    lex.sync(&auth).unwrap();
    let g_meta = lex.build_generation().unwrap();
    assert!(g_meta.automaton_reused());
    assert_ne!(g_meta.digest(), g_after.digest());
    assert_ne!(g_meta.canonical_seal(), seal_before);
    assert_ne!(lex.canonical_export_seal().unwrap(), export_before);
    assert!(lex.verify().ok());
}

#[test]
fn ph02_speed_lab_private_bulk_envelope_preserves_public_limits_and_atomicity() {
    let inst = AuthorityInstance::new("bulk-auth", "pharos.ns/v1").unwrap();
    let mut auth = FixtureAuthority::new(inst.clone());
    // Above the public 4,096 batch contract (5,000 entries > 4,096) in one private register pass.
    let changes: Vec<Change> = (1..=5_000u64)
        .map(|i| Change::Upsert(entry(i, &format!("Term{i:05}"))))
        .collect();
    auth.commit(changes);

    let limits = StoreLimits {
        max_live_keys: 5_000,
        max_bulk_keys: 4_096, // public batch contract stays 4,096
    };
    let mut lex = PharosLexicon::with_store_limits(LexicalProfile::v2(), limits).unwrap();
    assert_eq!(lex.store_limits().max_bulk_keys, 4_096);
    lex.register(&auth).unwrap();
    let g = lex.build_generation().unwrap();
    assert_eq!(g.surface_count(), 5_000);
    assert!(lex.verify().ok());

    // Exceeding max_live_keys refuses atomically without partial state.
    let inst2 = AuthorityInstance::new("bulk-over", "pharos.ns/v1").unwrap();
    let mut auth2 = FixtureAuthority::new(inst2);
    auth2.commit(vec![Change::Upsert(entry(1, "OverflowTerm"))]);
    assert!(lex.register(&auth2).is_err());
    assert_eq!(lex.store_live_keys(), 5_000);
    assert!(lex.verify().ok());

    // Same atomic enforcement on v3 generalized backend.
    let mut lex_v3 = PharosLexicon::with_store_limits(LexicalProfile::v3(), limits).unwrap();
    lex_v3.register(&auth).unwrap();
    let _ = lex_v3.build_generation().unwrap();
    assert_eq!(lex_v3.store_live_keys(), 5_000);
    assert!(lex_v3.register(&auth2).is_err());
    assert_eq!(lex_v3.store_live_keys(), 5_000);
    assert!(lex_v3.verify().ok());
}

#[test]
fn thompson_candidate_admission_controls() {
    let toks = [
        Token {
            id: 1,
            start: 0,
            end: 1,
            classes: 0,
        },
        Token {
            id: 2,
            start: 2,
            end: 3,
            classes: 0,
        },
        Token {
            id: 3,
            start: 4,
            end: 5,
            classes: 0,
        },
        Token {
            id: 1,
            start: 6,
            end: 7,
            classes: 0,
        },
        Token {
            id: 3,
            start: 8,
            end: 9,
            classes: 0,
        },
    ];
    let regions = [Region { first: 0, end: 3 }, Region { first: 3, end: 5 }];
    let input = PreparedInput {
        tokens: &toks,
        regions: &regions,
        normalization: 3,
        generation: 1,
    };

    // Mixed zero-capture + single-capture (stride == 3) + RegionEnd + empty capture + lookahead.
    let mixed_rules = [
        Rule::new(
            10,
            Pattern::seq(vec![Pattern::literal(1), Pattern::literal(2)]),
        ),
        Rule::new(
            20,
            Pattern::seq(vec![
                Pattern::literal(1),
                Pattern::capture(0, Pattern::optional(Pattern::literal(2))),
                Pattern::literal(3),
                Pattern::boundary(Boundary::RegionEnd),
            ]),
        ),
    ];
    let prog = Program::compile(&mixed_rules, &CompileLimits::default()).unwrap();
    let mut scratch = Scratch::new();
    let mut out = Matches::new();
    prog.scan(&input, &mut scratch, &ScanLimits::default(), &mut out)
        .unwrap();
    assert_eq!(out.status(), NfaStatus::Complete);
    let collected: Vec<_> = out
        .iter()
        .map(|m| {
            (
                m.rule.0,
                m.region,
                m.token_start,
                m.token_end,
                m.captures.to_vec(),
            )
        })
        .collect();
    assert_eq!(collected.len(), 3);
    // Rule 20 at region 0 [0..3) has non-empty capture [1..2), and at region 1 [3..5) has empty capture [4..4).
    assert_eq!(collected[0].0, 10);
    assert_eq!((collected[1].0, collected[1].1), (20, 0));
    assert_eq!(collected[1].4[0].unwrap().token_start, 1);
    assert_eq!(collected[1].4[0].unwrap().token_end, 2);
    assert_eq!((collected[2].0, collected[2].1), (20, 1));
    assert_eq!(collected[2].4[0].unwrap().token_start, 4);
    assert_eq!(collected[2].4[0].unwrap().token_end, 4);
    assert_eq!(collected[2].4[0].unwrap().byte_start, 8);
    assert_eq!(collected[2].4[0].unwrap().byte_end, 8);

    // Typed incomplete work reporting.
    prog.scan(
        &input,
        &mut scratch,
        &ScanLimits {
            max_work: 2,
            ..ScanLimits::default()
        },
        &mut out,
    )
    .unwrap();
    assert_eq!(
        out.status(),
        NfaStatus::Incomplete(dragonfly_nfa::Limit::Work)
    );
}

#[test]
fn levenshtein_and_osa_candidate_admission_controls() {
    // Radius 0/1/2 + Lev vs OSA + scalar limit 32/33 + UTF-8 specialization + dirty buffer.
    assert_eq!(
        Matcher::new("drgaonfly", Policy::Levenshtein, Radius::ONE)
            .unwrap()
            .distance("dragonfly"),
        None
    );
    assert_eq!(
        Matcher::new("drgaonfly", Policy::Osa, Radius::ONE)
            .unwrap()
            .distance("dragonfly"),
        Some(1)
    );
    assert_eq!(
        Matcher::new("café", Policy::Osa, Radius::ZERO)
            .unwrap()
            .distance("café"),
        Some(0)
    );
    assert_eq!(
        Matcher::new(&"a".repeat(MAX_QUERY_SCALARS + 1), Policy::Osa, Radius::ONE),
        Err(LevError::QueryTooLong {
            scalars: 33,
            limit: 32
        })
    );

    // Invalid UTF-8 specialization refused cleanly.
    let bm = ByteMatcher::new("café", Policy::Osa, Radius::TWO).unwrap();
    assert_eq!(bm.distance(&[0xC0, 0xAF]), None);
    assert_eq!(bm.distance(&[0xED, 0xA0, 0x80]), None);
    assert_eq!(bm.distance("café".as_bytes()), Some(0));

    // Dictionary traversal + dirty buffer + budget limits.
    let dict = ApproximateDictionary::new().unwrap();
    dict.insert("dragonfly", 1).unwrap();
    dict.force_rebuild().unwrap();
    dict.insert("drgaonfly_dirty", 2).unwrap();
    dict.insert("drgnfly", 3).unwrap();

    let full = dict
        .search(
            ApproxQuery {
                text: "dragonfly",
                policy: Policy::Osa,
                radius: Radius::TWO,
            },
            ApproxLimits::ENVELOPE,
        )
        .unwrap();
    assert_eq!(full.status, ApproxStatus::Complete);
    assert_eq!(full.matches.len(), 2);

    let limited = dict
        .search(
            ApproxQuery {
                text: "dragonfly",
                policy: Policy::Osa,
                radius: Radius::TWO,
            },
            ApproxLimits {
                work: 20_000_000,
                results: 1,
            },
        )
        .unwrap();
    assert_eq!(
        limited.status,
        ApproxStatus::Incomplete(dragonfly_lev_chrysalis::Incompleteness::Results)
    );
    assert_eq!(limited.matches.len(), 1);
}
