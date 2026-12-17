//! Native Consumer Demonstrations (PH-03K section 47, all 10 scenarios via public native API).

use dragonfly_alex::ScopeKey;
use dragonfly_lev::{Policy, Radius};
use dragonfly_lev_chrysalis::Limits as ApproxLimits;
use dragonfly_nfa::{CompileLimits, Pattern, ScanLimits};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::{
    AcquisitionBudget, AcquisitionMode, ApproximatePopulation, ApproximateQuerySpec,
    AuthorityEntry, AuthorityInstance, Change, CooperationPolicy, Currentness,
    ExactToStructuralPolicy, IdentityRef, LexicalProfile, Lifecycle, PharosLexicon, SourceBinding,
    StructuralRuleSpec, StructuralToApproxPolicy, StructuralVocabulary,
};
use std::sync::Arc;

fn entry(id: u64, label: &str, aliases: Vec<&str>) -> AuthorityEntry {
    AuthorityEntry {
        local_id: id,
        label: label.to_owned(),
        aliases: aliases.into_iter().map(str::to_owned).collect(),
        kind: None,
        scope: ScopeKey::default(),
        lifecycle: Lifecycle::Live,
    }
}

fn main() {
    let inst = AuthorityInstance::new("demo-auth", "pharos.demo/v1").unwrap();
    let mut auth = FixtureAuthority::new(inst.clone());
    auth.commit(vec![
        Change::Upsert(entry(1, "Harbor Beacon", vec!["Beacon"])),
        Change::Upsert(entry(
            2,
            "National Aeronautics and Space Administration",
            vec!["NASA"],
        )),
        Change::Upsert(entry(3, "Café", vec![])),
        Change::Upsert(entry(4, "Shared Name", vec!["Twin"])),
        Change::Upsert(entry(5, "Other Name", vec!["Twin"])),
    ]);

    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&auth).unwrap();

    let mut vocab = StructuralVocabulary::new();
    let t_said = vocab.define("said", 0);
    lex.set_structural_rules(
        Arc::new(vocab),
        vec![StructuralRuleSpec {
            id: 1,
            version: 1,
            name: "attribution_cue".into(),
            domain: "narrative".into(),
            pattern: Pattern::seq(vec![
                Pattern::capture(0, Pattern::any()),
                Pattern::literal(t_said),
            ]),
            approx_capture_slots: vec![0],
        }],
        CompileLimits::default(),
    )
    .unwrap();

    let g1 = lex.build_generation().unwrap();

    // 1. Exact-only recognition (Zero Thompson / Zero Approx work)
    let ex1 = lex
        .acquire(
            "Harbor Beacon at dawn.",
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();
    assert_eq!(ex1.candidates.len(), 2); // overlapping "Harbor Beacon" + "Beacon"
    assert_eq!(lex.select(&ex1).unwrap().spans.len(), 1);

    // 2. Generalized multiword + Unicode recognition (>4 tokens & accented Café)
    let ex2 = lex
        .acquire(
            "National Aeronautics and Space Administration met at Café.",
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();
    assert_eq!(ex2.candidates.len(), 2);

    // 3. Structural witness acquisition
    let prep3 = lex
        .prepare_source(
            "someone said wait.",
            SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();
    let st3 = lex
        .acquire_structural(&prep3, &SourceBinding::Unbound, &ScanLimits::default())
        .unwrap();
    assert_eq!(st3.witnesses.len(), 1);

    // 4. Approximate lexical acquisition ("Habor Beacon" -> distance 1)
    let ap4 = lex
        .acquire_approximate(
            &ApproximateQuerySpec {
                query_text: "Habor Beacon".into(),
                source_span: None,
                policy: Policy::Osa,
                radius: Radius::ONE,
                limits: ApproxLimits::ENVELOPE,
                scope: ScopeKey::default(),
            },
            ApproximatePopulation::AdmittedSurfaces,
        )
        .unwrap();
    assert_eq!(ap4.candidates[0].distance, 1);

    // 5 & 6. Exact-guided structural + Structure-guided approximate cooperation
    let prep56 = lex
        .prepare_source(
            "Beacn said wait.",
            SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();
    let coop = lex
        .acquire_with_mode(
            &prep56,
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
    assert!(coop.receipt.is_some());

    // 7. Ambiguous evidence without automatic resolution ("Twin")
    let ex7 = lex
        .acquire(
            "Twin",
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionBudget::FROZEN,
        )
        .unwrap();
    let sel7 = lex.select(&ex7).unwrap();
    assert_eq!(sel7.spans.len(), 1);

    // 8. Explicit incomplete execution (literal occurrence bound = 1)
    let ex8 = lex
        .acquire(
            "Harbor Beacon and Harbor Beacon",
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionBudget {
                max_source_bytes: 65_536,
                max_literal_occurrences: 1,
                max_candidates: 16_384,
            },
        )
        .unwrap();
    assert!(!ex8.is_complete());

    // 9. Generation reuse across metadata/governance mutation
    auth.commit(vec![Change::Govern(vec![inst.id.clone()])]);
    lex.sync(&auth).unwrap();
    let g2 = lex.build_generation().unwrap();
    assert!(g2.automaton_reused());

    // 10. Historical evidence handling against `g1` after `g2` published
    let hist = lex
        .acquire_in_with_mode(
            &g1,
            &prep3,
            &ScopeKey::default(),
            &SourceBinding::Unbound,
            AcquisitionMode::Structural,
            &pharos_lexicon::PermissiveAccess,
        )
        .unwrap();
    assert_eq!(hist.currentness, Currentness::Historical);
    let _ = IdentityRef::of(&inst, 1);

    println!("All 10 PH-03 native consumer demonstrations passed cleanly.");
}
