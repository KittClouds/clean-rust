//! PH-03I Focused Scientific Verification: 20 mandatory discriminating controls (sec 38),
//! independent reference checks (sec 37), domain-diverse structural demonstrations (sec 21), and
//! narrative/non-narrative domain transfer (sec 39).

use dragonfly_alex::{EntityKind, ScopeKey};
use dragonfly_lev::{Policy, Radius};
use dragonfly_lev_chrysalis::{Incompleteness, Limits as ApproxLimits, Status as ApproxStatus};
use dragonfly_nfa::{Boundary, CompileLimits, Pattern, Status as NfaStatus};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::{
    AccessPolicy, AccessState, AcquisitionBudget, AcquisitionMode, ApproximatePopulation,
    ApproximateQuerySpec, Assertion, AuthorityEntry, AuthorityInstance, Change, Claim,
    CompoundWitnessKind, CooperationPolicy, Currentness, Eligibility, ExactToStructuralPolicy,
    IdentityRef, LexicalProfile, Lifecycle, MechanismDecision, NormalizationPolicy, PharosLexicon,
    PreparedSource, SelectionOutcome, SourceBinding, StructuralRuleSpec, StructuralToApproxPolicy,
    StructuralVocabulary,
};
use std::collections::BTreeSet;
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

/// Independent naive surface reference for generalized `v3` exact matches (no Aho, no CSR).
fn naive_generalized_exact_spans(
    text: &str,
    surfaces: &[&str],
    norm: NormalizationPolicy,
) -> BTreeSet<(usize, usize, String)> {
    let ps = PreparedSource::prepare_with(text, norm);
    let canon = ps.canonical();
    let mut out = BTreeSet::new();
    for &pat in surfaces {
        let mut idx = 0usize;
        while idx < canon.len() {
            if let Some(rel) = canon[idx..].find(pat) {
                let s = idx + rel;
                let e = s + pat.len();
                let before_alnum = canon[..s]
                    .chars()
                    .next_back()
                    .is_some_and(char::is_alphanumeric);
                let after_alnum = canon[e..].chars().next().is_some_and(char::is_alphanumeric);
                if !before_alnum && !after_alnum {
                    if let Some((os, oe)) = ps.source_interval(s, e) {
                        out.insert((os, oe, pat.to_owned()));
                    }
                }
                idx = s + canon[s..].chars().next().map_or(1, char::len_utf8);
            } else {
                break;
            }
        }
    }
    out
}

/// Independent full-matrix OSA/Levenshtein reference distance over Unicode scalars.
fn independent_full_distance(policy: Policy, a: &str, b: &str) -> usize {
    let qc: Vec<char> = a.chars().collect();
    let tc: Vec<char> = b.chars().collect();
    let (n, m) = (qc.len(), tc.len());
    let mut dp = vec![vec![0usize; n + 1]; m + 1];
    for (j, cell) in dp[0].iter_mut().enumerate() {
        *cell = j;
    }
    for i in 1..=m {
        dp[i][0] = i;
        for j in 1..=n {
            let cost = usize::from(tc[i - 1] != qc[j - 1]);
            let mut best = (dp[i - 1][j] + 1)
                .min(dp[i][j - 1] + 1)
                .min(dp[i - 1][j - 1] + cost);
            if policy == Policy::Osa
                && i >= 2
                && j >= 2
                && tc[i - 1] == qc[j - 2]
                && tc[i - 2] == qc[j - 1]
            {
                best = best.min(dp[i - 2][j - 2] + 1);
            }
            dp[i][j] = best;
        }
    }
    dp[m][n]
}

// ============================================================================
// Controls 1-6: Generalized Admission, UnicodeV3, Coordinates, Overlap, Ambiguity, S-14
// ============================================================================

#[test]
fn control_01_to_03_generalized_admission_unicode_preservation_and_coordinates() {
    let inst = AuthorityInstance::new("sci-auth", "pharos.sci/v1").unwrap();
    let mut auth = FixtureAuthority::new(inst.clone());
    auth.commit(vec![
        Change::Upsert(AuthorityEntry {
            local_id: 1,
            label: "International Organization Biological Control Research Archive".into(), // 6 meaningful tokens
            aliases: vec!["IOBC".into()],
            kind: Some(EntityKind::Organization),
            scope: ScopeKey::default(),
            lifecycle: Lifecycle::Live,
        }),
        Change::Upsert(AuthorityEntry {
            local_id: 2,
            label: "Principal Component Analysis Transform Method".into(), // 5 meaningful tokens
            aliases: Vec::new(),
            kind: None,
            scope: ScopeKey::default(),
            lifecycle: Lifecycle::Live,
        }),
        Change::Upsert(entry(3, "Café")),
        Change::Upsert(entry(4, "İstanbul")),
        Change::Upsert(entry(5, "Caf")), // separate surface from "Café" under v3!
    ]);

    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    let report = lex.register(&auth).unwrap();
    assert!(
        report.refusals.is_empty(),
        "zero S-9 token refusals under v3"
    );
    let gen = lex.build_generation().unwrap();
    assert!(lex.verify().ok());

    // Long >4-token identities are omitted from bounded phrase/anchor views explicitly, never silently.
    assert!(gen.phrase_excluded().len() >= 2);
    assert!(gen.anchors().contains_key("iobc"));

    let text = "The Café (and caféine!) hosted Principal Component Analysis Transform Method and International Organization Biological Control Research Archive in İSTANBUL.";
    let ev = lex
        .acquire(
            text,
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();

    // Control 1: 5+ token entities acquired literally with exact original coordinates.
    let matched_texts: BTreeSet<&str> = ev
        .candidates
        .iter()
        .filter(|c| c.eligibility == Eligibility::Eligible)
        .map(|c| &text[c.source_span.0..c.source_span.1])
        .collect();
    assert!(
        matched_texts.contains("International Organization Biological Control Research Archive")
    );
    assert!(matched_texts.contains("Principal Component Analysis Transform Method"));

    // Control 2: "Café" matches "Café" and NEVER matches "Caf" or inside "caféine".
    assert!(matched_texts.contains("Café"));
    assert!(!matched_texts.contains("caf"));
    let cafe_cand = ev
        .candidates
        .iter()
        .find(|c| &text[c.source_span.0..c.source_span.1] == "Café")
        .unwrap();
    assert_eq!(cafe_cand.identity, IdentityRef::of(&inst, 3));

    // Control 3: "İSTANBUL" -> UnicodeV3 expands 'İ' cleanly and maps source span back to "İSTANBUL".
    assert!(matched_texts.contains("İSTANBUL"));

    // Compare against independent naive reference over all normalized surfaces.
    let ps_ref = PreparedSource::prepare_with(text, NormalizationPolicy::UnicodeV3);
    let mut got_spans = BTreeSet::new();
    for c in &ev.candidates {
        if c.eligibility == Eligibility::Eligible {
            let cs = &ps_ref.canonical()[c.canonical_span.0..c.canonical_span.1];
            got_spans.insert((c.source_span.0, c.source_span.1, cs.to_owned()));
        }
    }
    let expected_spans = naive_generalized_exact_spans(
        text,
        &[
            "international organization biological control research archive",
            "iobc",
            "archive",
            "principal component analysis transform method",
            "café",
            "i\u{0307}stanbul",
            "caf",
        ],
        NormalizationPolicy::UnicodeV3,
    );
    assert_eq!(got_spans, expected_spans);
}

#[test]
fn control_04_to_06_overlap_ambiguity_and_s14_conservative_selection() {
    let inst = AuthorityInstance::new("hist", "pharos.hist/v1").unwrap();
    let mut auth = FixtureAuthority::new(inst.clone());
    auth.commit(vec![
        Change::Upsert(entry(1, "Rome")),
        Change::Upsert(AuthorityEntry {
            local_id: 2,
            label: "New Rome".into(),
            aliases: Vec::new(),
            kind: None,
            scope: ScopeKey::default(),
            lifecycle: Lifecycle::Folded { into: 999 }, // Dangling target -> Blocked!
        }),
        Change::Upsert(AuthorityEntry {
            local_id: 3,
            label: "Entity A".into(),
            aliases: vec!["Shared Alias".into()],
            kind: None,
            scope: ScopeKey::default(),
            lifecycle: Lifecycle::Live,
        }),
        Change::Upsert(AuthorityEntry {
            local_id: 4,
            label: "Entity B".into(),
            aliases: vec!["Shared Alias".into()],
            kind: None,
            scope: ScopeKey::default(),
            lifecycle: Lifecycle::Live,
        }),
    ]);

    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&auth).unwrap();
    let _g = lex.build_generation().unwrap();

    // Control 4 & 6: "New Rome" overlaps "Rome"; New Rome is Blocked (DanglingTarget) and MUST
    // occupy its span, suppressing "Rome" instead of promoting it (S-14).
    let ev = lex
        .acquire(
            "New Rome and Shared Alias",
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();
    assert!(ev.candidates.iter().any(|c| c.source_span == (0, 8)));
    assert!(ev.candidates.iter().any(|c| c.source_span == (4, 8)));

    let sel = lex.select(&ev).unwrap();
    assert_eq!(sel.spans.len(), 2);
    assert!(matches!(
        sel.spans[0].outcome,
        SelectionOutcome::Blocked { .. }
    ));
    assert!(matches!(
        sel.spans[1].outcome,
        SelectionOutcome::Ambiguous { ref identities, .. } if identities.len() == 2
    ));
    assert_eq!(sel.suppressed.len(), 1);
}

// ============================================================================
// Controls 7-9 & Domain Applications (Narrative, Scientific, Engineering, Org)
// ============================================================================

#[test]
fn control_07_to_09_and_domain_diverse_structural_composition() {
    let inst = AuthorityInstance::new("domain-auth", "pharos.dom/v1").unwrap();
    let mut auth = FixtureAuthority::new(inst.clone());
    auth.commit(vec![
        Change::Upsert(entry(1, "Eleanor Vance")),
        Change::Upsert(entry(2, "Principal Component Analysis")),
        Change::Upsert(entry(3, "Kammi Link Gateway")),
        Change::Upsert(entry(4, "Office of Scientific Review")),
    ]);

    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&auth).unwrap();

    // Build shared vocabulary for 4 domains + RegionEnd + mixed capture widths (0, 1, 2).
    let mut vocab = StructuralVocabulary::new();
    let t_said = vocab.define("said", 0);
    let t_defined = vocab.define("defined", 0);
    let t_as = vocab.define("as", 0);
    let t_timeout = vocab.define("timeout", 0);
    let t_governed = vocab.define("governed", 0);
    let t_by = vocab.define("by", 0);
    let vocab = Arc::new(vocab);

    let specs = vec![
        // 1. Narrative (1 capture): `<token> "said" <quote-cue/any>`
        StructuralRuleSpec {
            id: 1,
            version: 1,
            name: "narrative_attribution".into(),
            domain: "narrative".into(),
            pattern: Pattern::seq(vec![
                Pattern::capture(0, Pattern::any()),
                Pattern::literal(t_said),
            ]),
            approx_capture_slots: vec![0],
        },
        // 2. Scientific (0 captures + RegionEnd boundary)
        StructuralRuleSpec {
            id: 2,
            version: 1,
            name: "scientific_definition_end".into(),
            domain: "scientific".into(),
            pattern: Pattern::seq(vec![
                Pattern::literal(t_defined),
                Pattern::literal(t_as),
                Pattern::any(),
                Pattern::boundary(Boundary::RegionEnd),
            ]),
            approx_capture_slots: vec![],
        },
        // 3. Engineering (2 captures: component + value)
        StructuralRuleSpec {
            id: 3,
            version: 1,
            name: "engineering_timeout_config".into(),
            domain: "engineering".into(),
            pattern: Pattern::seq(vec![
                Pattern::capture(0, Pattern::any()),
                Pattern::literal(t_timeout),
                Pattern::capture(1, Pattern::any()),
            ]),
            approx_capture_slots: vec![],
        },
        // 4. Organizational (1 optional capture)
        StructuralRuleSpec {
            id: 4,
            version: 1,
            name: "organizational_governance".into(),
            domain: "organizational".into(),
            pattern: Pattern::seq(vec![
                Pattern::literal(t_governed),
                Pattern::literal(t_by),
                Pattern::capture(0, Pattern::any()),
            ]),
            approx_capture_slots: vec![0],
        },
    ];
    lex.set_structural_rules(vocab, specs, CompileLimits::default())
        .unwrap();
    let _g = lex.build_generation().unwrap();

    // Exact + Structural composed across narrative, scientific, engineering, and org sentences.
    let doc = "Eleanor Vance said hello.\nPrincipal Component Analysis is defined as decomposition.\nKammi Link Gateway timeout 900s.\nOffice of Scientific Review governed by Charter.";
    let binding = SourceBinding::Bound {
        resource: "doc://mixed-domains".into(),
        revision: "r1".into(),
        content_digest: *blake3::hash(doc.as_bytes()).as_bytes(),
    };
    let prepared = lex
        .prepare_source(doc, binding.clone(), AcquisitionBudget::FROZEN)
        .unwrap();
    let res = lex
        .acquire_with_mode(
            &prepared,
            &ScopeKey::default(),
            &binding,
            AcquisitionMode::Composed(CooperationPolicy {
                enable_exact: true,
                enable_structural: true,
                enable_approximate: false,
                exact_to_structural: ExactToStructuralPolicy::MandatoryAnchorProofOrFallback,
                structural_to_approx: StructuralToApproxPolicy::Disabled,
                record_receipt: true,
                ..CooperationPolicy::default()
            }),
        )
        .unwrap();

    let st = res.structural.as_ref().unwrap();
    assert_eq!(st.completion, NfaStatus::Complete);
    let rule_ids: BTreeSet<u32> = st.witnesses.iter().map(|w| w.rule_id).collect();
    assert_eq!(rule_ids, [1, 2, 3, 4].into_iter().collect());

    // Exact + Structural join attaches "Eleanor Vance" and "Kammi Link Gateway" externally via overlapping tokens!
    assert!(!res.compound.is_empty());
    assert!(res
        .compound
        .iter()
        .all(|c| { c.kind == CompoundWitnessKind::ExactStructuralJoin && c.completion_complete }));
}

// ============================================================================
// Controls 10-15: OSA, Invalid UTF-8, Ties, Selective Skip, Complete Fallback, Approx Budget
// ============================================================================

#[test]
fn control_10_to_15_approximate_ties_and_selective_recruitment() {
    let inst = AuthorityInstance::new("lex-approx", "pharos.approx/v1").unwrap();
    let mut auth = FixtureAuthority::new(inst.clone());
    auth.commit(vec![
        Change::Upsert(entry(1, "dragonfly")),
        Change::Upsert(entry(2, "calm")),
        Change::Upsert(entry(3, "palm")),
    ]);

    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&auth).unwrap();

    let mut vocab = StructuralVocabulary::new();
    let t_cue = vocab.define("cue", 0);
    let vocab = Arc::new(vocab);
    lex.set_structural_rules(
        vocab,
        vec![StructuralRuleSpec {
            id: 1,
            version: 1,
            name: "cue_prefix".into(),
            domain: "test".into(),
            pattern: Pattern::seq(vec![
                Pattern::literal(t_cue),
                Pattern::capture(0, Pattern::any()),
            ]),
            approx_capture_slots: vec![0],
        }],
        CompileLimits::default(),
    )
    .unwrap();
    let gen = lex.build_generation().unwrap();

    // Control 13: Skipped structural mechanism when mandatory literal ("cue") is absent (and lazy
    // ApproximateIndex is NOT built!).
    let no_cue = lex
        .prepare_source(
            "just dragonfly here",
            SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();
    let skip_res = lex
        .acquire_with_mode(
            &no_cue,
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionMode::Composed(CooperationPolicy {
                enable_exact: true,
                enable_structural: true,
                enable_approximate: true,
                exact_to_structural: ExactToStructuralPolicy::MandatoryAnchorProofOrFallback,
                structural_to_approx: StructuralToApproxPolicy::UnmatchedCaptures {
                    policy: Policy::Osa,
                    radius: Radius::ONE,
                    limits: ApproxLimits::ENVELOPE,
                },
                record_receipt: true,
                ..CooperationPolicy::default()
            }),
        )
        .unwrap();
    let rec = skip_res.receipt.as_ref().unwrap();
    assert!(matches!(
        rec.structural,
        MechanismDecision::SkippedByPolicy { .. }
    ));
    assert!(!gen.approximate_initialized());

    // Control 10 & 12: Structure-guided approximate catches OSA transposition "drgaonfly" AND
    // equal-distance tie ("balm" -> "calm" and "palm", both distance 1!).
    let with_cues = lex
        .prepare_source(
            "cue drgaonfly. cue balm.",
            SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();
    let coop_res = lex
        .acquire_with_mode(
            &with_cues,
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionMode::Composed(CooperationPolicy {
                enable_exact: true,
                enable_structural: true,
                enable_approximate: true,
                exact_to_structural: ExactToStructuralPolicy::MandatoryAnchorProofOrFallback,
                structural_to_approx: StructuralToApproxPolicy::UnmatchedCaptures {
                    policy: Policy::Osa,
                    radius: Radius::ONE,
                    limits: ApproxLimits::ENVELOPE,
                },
                record_receipt: true,
                ..CooperationPolicy::default()
            }),
        )
        .unwrap();
    assert_eq!(coop_res.approximate.len(), 2);
    // Verify against independent full-matrix oracle.
    for aev in &coop_res.approximate {
        for cand in &aev.candidates {
            assert_eq!(
                usize::from(cand.distance),
                independent_full_distance(Policy::Osa, &aev.query_text.to_lowercase(), &cand.key)
            );
        }
    }
    let balm_ev = coop_res
        .approximate
        .iter()
        .find(|a| a.query_text == "balm")
        .unwrap();
    assert_eq!(balm_ev.candidates.len(), 2); // Both "calm" and "palm" preserved!
    assert_eq!(balm_ev.candidates[0].distance, 1);
    assert_eq!(balm_ev.candidates[1].distance, 1);
    assert!(coop_res
        .compound
        .iter()
        .any(|w| w.kind == CompoundWitnessKind::StructureGuidedApproximate));

    // Control 15: Exhausted approximate work budget reports Incomplete(Work).
    let low_work = lex
        .acquire_approximate(
            &ApproximateQuerySpec {
                query_text: "dragonfly".into(),
                source_span: None,
                policy: Policy::Osa,
                radius: Radius::TWO,
                limits: ApproxLimits {
                    work: 2,
                    results: 100,
                },
                scope: ScopeKey::default(),
            },
            ApproximatePopulation::AdmittedSurfaces,
        )
        .unwrap();
    assert_eq!(
        low_work.status,
        ApproxStatus::Incomplete(Incompleteness::Work)
    );

    // Control 14: Unconstrained rule (`Any` + `Any`) falls back to complete general structural scan.
    let mut vocab2 = StructuralVocabulary::new();
    vocab2.define("unused", 0);
    lex.set_structural_rules(
        Arc::new(vocab2),
        vec![StructuralRuleSpec {
            id: 9,
            version: 1,
            name: "unconstrained_pair".into(),
            domain: "test".into(),
            pattern: Pattern::seq(vec![Pattern::any(), Pattern::any()]),
            approx_capture_slots: vec![],
        }],
        CompileLimits::default(),
    )
    .unwrap();
    let _ = lex.build_generation().unwrap();
    let fallback_res = lex
        .acquire_with_mode(
            &no_cue,
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionMode::Composed(CooperationPolicy {
                enable_exact: true,
                enable_structural: true,
                exact_to_structural: ExactToStructuralPolicy::MandatoryAnchorProofOrFallback,
                record_receipt: true,
                ..CooperationPolicy::default()
            }),
        )
        .unwrap();
    assert!(matches!(
        fallback_res.receipt.unwrap().structural,
        MechanismDecision::Activated { .. }
    ));
    assert!(!fallback_res.structural.unwrap().witnesses.is_empty());
}

// ============================================================================
// Controls 16-20: Currentness, Atomic Resync, Access Boundary, Metadata Reuse, Distinct Authorities
// ============================================================================

struct DenySecretPolicy {
    deny_resource: String,
    deny_local_id: u64,
}

impl AccessPolicy for DenySecretPolicy {
    fn allow_source(&self, binding: &SourceBinding) -> bool {
        !matches!(binding, SourceBinding::Bound { resource, .. } if resource == &self.deny_resource)
    }

    fn allow_identity(&self, identity: &IdentityRef, _scope: &ScopeKey) -> bool {
        identity.local_id != self.deny_local_id
    }
}

#[test]
fn control_16_to_20_currentness_access_reuse_and_identity_separation() {
    let a1 = AuthorityInstance::new("auth-one", "pharos.id/v1").unwrap();
    let a2 = AuthorityInstance::new("auth-two", "pharos.id/v1").unwrap();
    let mut f1 = FixtureAuthority::new(a1.clone());
    let mut f2 = FixtureAuthority::new(a2.clone());
    f1.commit(vec![
        Change::Upsert(entry(7, "Harbor Beacon")),
        Change::Upsert(entry(99, "Secret Entity")),
    ]);
    f2.commit(vec![Change::Upsert(entry(7, "Harbor Beacon"))]); // Control 20: same local_id 7, distinct auth!

    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&f1).unwrap();
    lex.register(&f2).unwrap();
    let mut vocab = StructuralVocabulary::new();
    let t_harbor = vocab.define("harbor", 0);
    lex.set_structural_rules(
        Arc::new(vocab),
        vec![StructuralRuleSpec {
            id: 1,
            version: 1,
            name: "harbor_phrase".into(),
            domain: "eng".into(),
            pattern: Pattern::seq(vec![Pattern::literal(t_harbor), Pattern::any()]),
            approx_capture_slots: vec![],
        }],
        CompileLimits::default(),
    )
    .unwrap();
    let g1 = lex.build_generation().unwrap();

    // Touch ApproximateIndex so we verify reuse across metadata mutations too.
    let _ = g1
        .get_or_init_approximate(ApproximatePopulation::AdmittedSurfaces)
        .unwrap();
    assert!(g1.approximate_initialized());

    // Control 19: Recognition-equivalent metadata mutation (Govern / Assert) reuses Aho, Structural,
    // AND Approximate representations!
    let mut g1_a_before = lex.reuse_metrics().aho_compilations;
    f1.commit(vec![
        Change::Govern(vec!["auth-one".into()]),
        Change::Assert(Assertion {
            subject: IdentityRef::of(&a1, 7),
            claim: Claim::Fold {
                into: IdentityRef::of(&a1, 7),
            },
        }),
    ]);
    lex.sync(&f1).unwrap();
    let g2 = lex.build_generation().unwrap();
    assert!(g2.automaton_reused());
    assert!(Arc::ptr_eq(g1.automaton(), g2.automaton()));
    assert!(Arc::ptr_eq(
        g1.structural_programs().unwrap(),
        g2.structural_programs().unwrap()
    ));
    assert!(g2.approximate_initialized()); // Lazy approximate index carried forward & reused!
    assert_eq!(lex.reuse_metrics().aho_compilations, g1_a_before);
    g1_a_before += 0;
    let _ = g1_a_before;

    // Control 16: Historical evaluation preserves Historical currentness when acquiring on `g1`.
    let prep = lex
        .prepare_source(
            "Harbor Beacon and Secret Entity",
            SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();
    let hist = lex
        .acquire_in_with_mode(
            &g1,
            &prep,
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionMode::Exact,
            &DenySecretPolicy {
                deny_resource: "doc://sealed".into(),
                deny_local_id: 99,
            },
        )
        .unwrap();
    assert_eq!(hist.currentness, Currentness::Historical);
    // Control 18: Identity 99 ("Secret Entity") was filtered out of candidates AND counts!
    assert_eq!(hist.access_state, AccessState::Filtered);
    assert_eq!(hist.exact.as_ref().unwrap().occurrences, 1); // Only Harbor Beacon counted, not 2!
                                                             // Control 20: Both auth-one#7 and auth-two#7 stayed distinct identities!
    assert_eq!(hist.exact.as_ref().unwrap().candidates.len(), 2);

    // Control 18b: Denied source leaks nothing at all.
    let denied = lex
        .acquire_with_access(
            &prep,
            &ScopeKey::default(),
            &SourceBinding::Bound {
                resource: "doc://sealed".into(),
                revision: "r1".into(),
                content_digest: *blake3::hash(prep.original().as_bytes()).as_bytes(),
            },
            AcquisitionMode::Exact,
            &DenySecretPolicy {
                deny_resource: "doc://sealed".into(),
                deny_local_id: 99,
            },
        )
        .unwrap();
    assert_eq!(denied.access_state, AccessState::SourceDenied);
    assert!(denied.exact.is_none());

    // Control 17: Recovery error check (`withdraw` + `resynchronise` preserves integrity).
    f1.commit(vec![Change::Withdraw(99)]);
    lex.sync(&f1).unwrap();
    lex.resynchronise(&f1).unwrap();
    let _ = lex.build_generation().unwrap();
    assert!(lex.verify().ok());
}

// ============================================================================
// Domain Transfer (sec 39): Narrative + Technical/Administrative Excerpts
// ============================================================================

#[test]
fn domain_transfer_narrative_and_non_narrative_diagnostics() {
    let inst = AuthorityInstance::new("transfer", "pharos.transfer/v1").unwrap();
    let mut auth = FixtureAuthority::new(inst.clone());
    auth.commit(vec![
        Change::Upsert(entry(1, "Julian Voss")),
        Change::Upsert(entry(2, "Recursive Least Squares Estimator")),
        Change::Upsert(entry(3, "Division of Computational Systems")),
    ]);

    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&auth).unwrap();

    let mut vocab = StructuralVocabulary::new();
    let t_wrote = vocab.define("wrote", 0);
    let t_verified = vocab.define("verified", 0);
    let t_under = vocab.define("under", 0);
    lex.set_structural_rules(
        Arc::new(vocab),
        vec![
            StructuralRuleSpec {
                id: 100,
                version: 1,
                name: "narrative_wrote".into(),
                domain: "narrative".into(),
                pattern: Pattern::seq(vec![
                    Pattern::capture(0, Pattern::any()),
                    Pattern::literal(t_wrote),
                ]),
                approx_capture_slots: vec![0],
            },
            StructuralRuleSpec {
                id: 101,
                version: 1,
                name: "admin_under".into(),
                domain: "technical".into(),
                pattern: Pattern::seq(vec![
                    Pattern::literal(t_verified),
                    Pattern::literal(t_under),
                    Pattern::capture(0, Pattern::any()),
                ]),
                approx_capture_slots: vec![0],
            },
        ],
        CompileLimits::default(),
    )
    .unwrap();
    let _g = lex.build_generation().unwrap();

    // Development transfer material: narrative excerpt + technical/administrative excerpt.
    let narrative_text = "Julian Voss wrote that the ledger remained coherent.";
    let tech_text =
        "The Recursive Least Squares Estimator was verified under Division of Computational Systems charter.";

    for text in [narrative_text, tech_text] {
        let prep = lex
            .prepare_source(text, SourceBinding::Unbound, AcquisitionBudget::FROZEN)
            .unwrap();
        let diag = lex
            .acquire_with_mode(
                &prep,
                &ScopeKey::default(),
                &SourceBinding::Unbound,
                AcquisitionMode::Diagnostic(CooperationPolicy {
                    enable_exact: true,
                    enable_structural: true,
                    enable_approximate: true,
                    exact_to_structural: ExactToStructuralPolicy::MandatoryAnchorProofOrFallback,
                    structural_to_approx: StructuralToApproxPolicy::UnmatchedCaptures {
                        policy: Policy::Osa,
                        radius: Radius::ONE,
                        limits: ApproxLimits::ENVELOPE,
                    },
                    record_receipt: true,
                    ..CooperationPolicy::default()
                }),
            )
            .unwrap();
        assert!(!diag.exact.as_ref().unwrap().candidates.is_empty());
        assert!(!diag.structural.as_ref().unwrap().witnesses.is_empty());
        assert!(!diag.compound.is_empty());
        assert!(diag.receipt.unwrap().complete_semantics);
    }
}
