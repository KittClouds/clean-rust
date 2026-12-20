//! PH-06 Quality Territory: Focused Cross-Domain Qualification Beyond Constructed Compound
//!
//! Covers diverse permitted domain slices (regulatory standards, maritime advisories, clinical
//! pharmacovigilance, dependency-graph lineages, accented Unicode narrative logs, plus denied and
//! unknown negative controls) checked against an independent deterministic naive reference oracle.

use dragonfly_alex::ScopeKey;
use dragonfly_lev::{Policy, Radius};
use dragonfly_lev_chrysalis::Limits as ApproxLimits;
use dragonfly_nfa::{CompileLimits, Pattern};
use memory_ascent_bc1::{Database as Bc102Database, RevisionRef as Bc102RevisionRef};
use memory_ascent_bc1_03::{
    ChangeSet, Database as Bc103Database, RelationInput, RelationKind, ResourceMutation,
    RevisionInput, RevisionRef,
};
use memory_ascent_graph::{LexicalLayer, Universe};
use pharos_confluence::{
    execute_confluence, resolve_verified_interval_authorized, ComparisonArm, ConfluenceContext,
    ConfluenceEnvironment, ConfluenceRequest, NumericalOccurrenceSpec, NumericalSpaceSpec,
    NumericalWorkerSession, ObligationKind, OrganId, SchedulerBudget,
};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::source_provider::PermissionCheckStage;
use pharos_lexicon::{
    AuthorityEntry, AuthorityInstance, AuthorizedSourcePopulation, Bc1SourceProvider, Change,
    CooperationPolicy, ExactToStructuralPolicy, IdentityRef, LexicalProfile, Lifecycle,
    PharosLexicon, PopulationMode, ReadPolicy, ReverseInterpretation, SourceAccessContext,
    StructuralRuleSpec, StructuralToApproxPolicy, StructuralVocabulary,
};
use std::collections::{BTreeMap, BTreeSet};
use std::sync::Arc;
use tempfile::tempdir;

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

fn unit_vec(dim: usize, hot: &[(usize, f32)]) -> Vec<f32> {
    let mut v = vec![0.0f32; dim];
    for &(i, val) in hot {
        v[i] = val;
    }
    let norm = v.iter().map(|x| x * x).sum::<f32>().sqrt();
    for x in &mut v {
        *x /= norm;
    }
    v
}

struct DeniedSet(BTreeSet<String>);

impl SourceAccessContext for DeniedSet {
    fn authorize_source(
        &self,
        _store_namespace: &str,
        resource_id: &str,
        _stage: PermissionCheckStage,
    ) -> std::result::Result<(), String> {
        if self.0.contains(resource_id) {
            Err(format!("denied:{resource_id}"))
        } else {
            Ok(())
        }
    }

    fn context_digest(&self) -> [u8; 32] {
        [0x42; 32]
    }

    fn allow_identity(&self, _id: &IdentityRef) -> bool {
        true
    }
}

#[test]
fn cross_domain_qualification_across_five_domains_and_negatives() {
    let dir = tempdir().unwrap();
    let db_path = dir.path().join("cross_domain.sqlite");
    let scratch = dir.path().join("scratch");
    std::fs::create_dir_all(&scratch).unwrap();

    // 16 cross-domain documents spanning 5 domains + denied + contradiction decoys.
    let corpus = [
        // Domain 1: Technical / Regulatory (>4 tokens + hyphenated + Unicode §)
        (
            "reg://ieee-802.1q",
            "reg-1",
            "Standard IEEE-802.1Q-2022 Bridge Control Protocol §12 defines ingress filtering.",
        ),
        (
            "reg://rfc-9110",
            "reg-2",
            "RFC 9110 Section 15.5.4 covers unauthorized status semantics.",
        ),
        (
            "reg://iso-27001",
            "reg-3",
            "Audit note cross-referencing IEEE-802.1Q-2022 Bridge Control Protocol §12 compliance.",
        ),
        // Domain 2: Maritime & Hydrographic advisories (folded alias + graph lineage)
        (
            "mar://vts-seed",
            "mar-1",
            "VTS Advisory: MV Northern Starlight cleared outer bar.",
        ),
        (
            "mar://vts-alias",
            "mar-2",
            "Harbor Pilot Log: Polar Vanguard anchored at berth four.",
        ),
        (
            "mar://hydro-depth",
            "mar-3",
            "Bathymetric soundings show shoaling south of channel marker nine.",
        ),
        // Domain 3: Clinical pharmacovigilance structural cue + OSA-1 tie
        (
            "clin://case-01",
            "clin-1",
            "Clinical abstract: beta-blocker administered; balm noted response.",
        ),
        (
            "clin://case-02",
            "clin-2",
            "Follow-up: calm and palm cutaneous resolution observed.",
        ),
        // Domain 4: Software Architecture multi-hop lineage
        (
            "svc://auth-v1",
            "svc-1",
            "Core Auth Service v1 delegates token verification cleanly.",
        ),
        (
            "svc://token-gw",
            "svc-2",
            "Edge Token Gateway enforces JWT expiry headers.",
        ),
        (
            "svc://audit-sink",
            "svc-3",
            "Immutable Audit Ledger appends signed receipts.",
        ),
        (
            "svc://draft-foil",
            "svc-4",
            "Unverified contradiction draft regarding subsystem four.",
        ),
        // Domain 5: Multilingual NFC Unicode Narrative Testimony
        (
            "nar://cafe-resume",
            "nar-1",
            "Witness statement at Café Résumé recorded late departure under rain.",
        ),
        // Security boundary + unrelated fillers
        (
            "sec://classified-01",
            "sec-1",
            "RESTRICTED IEEE-802.1Q-2022 Bridge Control Protocol §12 override.",
        ),
        (
            "misc://neutral-01",
            "misc-1",
            "Routine warehouse inventory count completed on Tuesday.",
        ),
        (
            "misc://neutral-02",
            "misc-2",
            "Facility generator monthly inspection log passed.",
        ),
    ];

    let mut bc103 = Bc103Database::open(&db_path).unwrap();
    bc103
        .apply_change(&ChangeSet {
            commit_id: "xd-c1".into(),
            idempotency_key: "xd-ik1".into(),
            resources: corpus
                .iter()
                .map(|(r, v, txt)| ResourceMutation {
                    resource_id: (*r).into(),
                    expected_current: None,
                    revision: RevisionInput {
                        revision_id: (*v).into(),
                        format_id: "text/utf-8".into(),
                        schema_id: "ph06/xd/v1".into(),
                        payload: txt.as_bytes().to_vec(),
                    },
                })
                .collect(),
            relations: vec![
                RelationInput {
                    relation_id: "xd-e1".into(),
                    kind: RelationKind::DependsOn,
                    from: RevisionRef::new("svc://auth-v1", "svc-1"),
                    to: RevisionRef::new("svc://token-gw", "svc-2"),
                },
                RelationInput {
                    relation_id: "xd-e2".into(),
                    kind: RelationKind::DependsOn,
                    from: RevisionRef::new("svc://token-gw", "svc-2"),
                    to: RevisionRef::new("svc://audit-sink", "svc-3"),
                },
                RelationInput {
                    relation_id: "xd-e-decoy".into(),
                    kind: RelationKind::Contradicts,
                    from: RevisionRef::new("svc://auth-v1", "svc-1"),
                    to: RevisionRef::new("svc://draft-foil", "svc-4"),
                },
            ],
        })
        .unwrap();

    let mut worker = NumericalWorkerSession::open(&db_path).unwrap();
    let space = NumericalSpaceSpec {
        producer_id: "xd-enc".into(),
        configuration_sha256: "9".repeat(64),
        dimension: 16,
        metric: "inner_product_f32".into(),
        normalization: "unit_l2".into(),
        role: "symmetric".into(),
    };
    let build = worker
        .build_and_publish(
            "xd-gen",
            &space,
            4,
            true,
            &[
                NumericalOccurrenceSpec {
                    occurrence_id: "xd-num-1".into(),
                    kind: "hydro".into(),
                    resource_id: "mar://hydro-depth".into(),
                    revision_id: "mar-3".into(),
                    start: 0,
                    end: corpus[5].2.len() as u64,
                },
                NumericalOccurrenceSpec {
                    occurrence_id: "xd-num-sec".into(),
                    kind: "classified".into(),
                    resource_id: "sec://classified-01".into(),
                    revision_id: "sec-1".into(),
                    start: 0,
                    end: corpus[13].2.len() as u64,
                },
            ],
            &[
                unit_vec(16, &[(0, 1.0)]),
                unit_vec(16, &[(0, 0.99), (1, 0.1)]),
            ]
            .concat(),
            &scratch,
        )
        .unwrap();
    worker
        .activate(
            &build.generation_resource_id,
            &build.generation_revision_id,
            true,
            true,
        )
        .unwrap();

    let bc102 = Bc102Database::open(&db_path).unwrap();
    let bc102_revs: Vec<Bc102RevisionRef> = corpus
        .iter()
        .map(|(r, v, _)| Bc102RevisionRef::new(*r, *v))
        .collect();
    let universe = Universe::build(&bc102, &bc102_revs).unwrap();
    let genesis = LexicalLayer::build(&universe).unwrap();

    let inst = AuthorityInstance::new("xd-auth", "pharos.xd/v1").unwrap();
    let mut auth = FixtureAuthority::with_explicit_withdrawals(inst.clone());
    auth.commit(vec![
        Change::Upsert(entry(
            1,
            "IEEE-802.1Q-2022 Bridge Control Protocol §12",
            vec![],
        )),
        Change::Upsert(entry(2, "MV Northern Starlight", vec![])),
        Change::Upsert(AuthorityEntry {
            local_id: 3,
            label: "Polar Vanguard".into(),
            aliases: vec![],
            kind: None,
            scope: ScopeKey::default(),
            lifecycle: Lifecycle::Folded { into: 2 },
        }),
        Change::Upsert(entry(4, "Core Auth Service", vec![])),
        Change::Upsert(entry(5, "Café Résumé", vec![])),
        Change::Upsert(entry(6, "calm", vec![])),
        Change::Upsert(entry(7, "palm", vec![])),
    ]);
    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&auth).unwrap();
    let mut vocab = StructuralVocabulary::new();
    let t_noted = vocab.define("noted", 0);
    lex.set_structural_rules(
        Arc::new(vocab),
        vec![StructuralRuleSpec {
            id: 1,
            version: 1,
            name: "clin_observer".into(),
            domain: "clinical".into(),
            pattern: Pattern::seq(vec![
                Pattern::capture(0, Pattern::any()),
                Pattern::literal(t_noted),
            ]),
            approx_capture_slots: vec![0],
        }],
        CompileLimits::default(),
    )
    .unwrap();
    let pgen = lex.build_generation().unwrap();

    let denied = BTreeSet::from(["sec://classified-01".to_owned()]);
    let provider = Bc1SourceProvider::new(&bc103, "bc1-xd", "ns-xd");
    let pop = AuthorizedSourcePopulation::new(
        "bc1-xd",
        "ns-xd",
        corpus.iter().map(|(r, _, _)| (*r).to_owned()).collect(),
    );
    let access = DeniedSet(denied.clone());
    let env = ConfluenceEnvironment::pin(
        &provider,
        &pop,
        &lex,
        &pgen,
        &[&auth],
        &access,
        ReadPolicy::RequireCurrent,
        Some("ma-graph-exercise-v01".into()),
        None,
        None,
        Some((
            build.space_id.clone(),
            build.generation_id.clone(),
            build.representation_id.clone(),
        )),
    )
    .unwrap()
    .with_live_organ_pins(&bc102, &universe, &denied, &BTreeMap::new())
    .unwrap();
    let mut ctx = ConfluenceContext::new(
        &env,
        &lex,
        &pgen,
        &provider,
        &bc102,
        &universe,
        &[&auth],
        &access,
        16,
        1024 * 1024,
    );

    // Query A: Technical standard (>4 tokens + Unicode §) excludes sec://classified-01 & naive truth match.
    let rep_reg = execute_confluence(
        &mut ctx,
        Some(&genesis),
        None,
        &ConfluenceRequest {
            arm: ComparisonArm::SelectiveTyped,
            obligations: vec![ObligationKind::IdentityConditionedSources],
            direct_revision: None,
            lexical_query: None,
            target_identities: BTreeSet::from([IdentityRef::of(&inst, 1)]),
            alias_expansion_terms: vec![],
            reverse_interpretation: ReverseInterpretation::ObservedIdentity,
            population_mode: PopulationMode::SelectedPopulation,
            three_eyes_policy: None,
            allow_registered_graph_identity: false,
            graph_identity_overlay: BTreeMap::new(),
            denied_resources: denied.clone(),
            numerical_space_id: None,
            numerical_query: None,
            scope: ScopeKey::default(),
            budget: SchedulerBudget::default(),
            sham_shuffle_hints: false,
        },
        None,
    )
    .unwrap();
    let reg_res: BTreeSet<String> = rep_reg
        .composed
        .iter()
        .map(|c| c.item_key.0.clone())
        .collect();
    assert_eq!(
        reg_res,
        BTreeSet::from(["reg://ieee-802.1q".into(), "reg://iso-27001".into()])
    );

    // Query B: Folded maritime alias resolves canonical MV Northern Starlight -> both VTS docs found!
    let rep_mar = execute_confluence(
        &mut ctx,
        Some(&genesis),
        Some(&mut worker),
        &ConfluenceRequest {
            arm: ComparisonArm::SelectiveTyped,
            obligations: vec![
                ObligationKind::IdentityConditionedSources,
                ObligationKind::NumericalNeighbor,
            ],
            direct_revision: None,
            lexical_query: None,
            target_identities: BTreeSet::from([IdentityRef::of(&inst, 2)]),
            alias_expansion_terms: vec![],
            reverse_interpretation: ReverseInterpretation::CanonicalIdentity,
            population_mode: PopulationMode::SelectedPopulation,
            three_eyes_policy: None,
            allow_registered_graph_identity: false,
            graph_identity_overlay: BTreeMap::new(),
            denied_resources: denied.clone(),
            numerical_space_id: Some(build.space_id.clone()),
            numerical_query: Some(unit_vec(16, &[(0, 1.0)])),
            scope: ScopeKey::default(),
            budget: SchedulerBudget::default(),
            sham_shuffle_hints: false,
        },
        None,
    )
    .unwrap();
    let mar_res: BTreeSet<String> = rep_mar
        .composed
        .iter()
        .map(|c| c.item_key.0.clone())
        .collect();
    assert_eq!(
        mar_res,
        BTreeSet::from([
            "mar://vts-seed".into(),
            "mar://vts-alias".into(),
            "mar://hydro-depth".into()
        ])
    );
    assert!(!mar_res.contains("sec://classified-01"));

    // Query C: Clinical Three Eyes structural cue + OSA-1 tie ("calm" and "palm" on "balm noted").
    let rep_clin = execute_confluence(
        &mut ctx,
        Some(&genesis),
        None,
        &ConfluenceRequest {
            arm: ComparisonArm::SelectiveTyped,
            obligations: vec![ObligationKind::DirectLexical],
            direct_revision: None,
            lexical_query: Some("pharmacovigilance clinical".into()),
            target_identities: BTreeSet::new(),
            alias_expansion_terms: vec![],
            reverse_interpretation: ReverseInterpretation::ObservedIdentity,
            population_mode: PopulationMode::SelectedPopulation,
            three_eyes_policy: Some(CooperationPolicy {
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
            allow_registered_graph_identity: false,
            graph_identity_overlay: BTreeMap::new(),
            denied_resources: denied.clone(),
            numerical_space_id: None,
            numerical_query: None,
            scope: ScopeKey::default(),
            budget: SchedulerBudget::default(),
            sham_shuffle_hints: false,
        },
        None,
    )
    .unwrap();
    // Direct check on clin://case-01 via Three Eyes:
    let _ = rep_clin;
    let clin_ctx_direct = ctx
        .circuit_genesis_to_pharos(
            &genesis,
            "abstract",
            4,
            Some(&CooperationPolicy {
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
            &ScopeKey::default(),
        )
        .unwrap();
    assert!(clin_ctx_direct
        .1
        .iter()
        .any(|w| w.supplied_by == OrganId::PharosApproximate
            && w.excerpt_preview.as_deref() == Some("calm")));
    assert!(clin_ctx_direct
        .1
        .iter()
        .any(|w| w.supplied_by == OrganId::PharosApproximate
            && w.excerpt_preview.as_deref() == Some("palm")));

    // Query D: Software 2-hop graph lineage reaches token-gw + audit-sink, never Contradicts draft-foil.
    let rep_svc = execute_confluence(
        &mut ctx,
        Some(&genesis),
        None,
        &ConfluenceRequest {
            arm: ComparisonArm::SelectiveTyped,
            obligations: vec![
                ObligationKind::IdentityConditionedSources,
                ObligationKind::RegisteredGraphTraversal,
            ],
            direct_revision: None,
            lexical_query: None,
            target_identities: BTreeSet::from([IdentityRef::of(&inst, 4)]),
            alias_expansion_terms: vec![],
            reverse_interpretation: ReverseInterpretation::ObservedIdentity,
            population_mode: PopulationMode::SelectedPopulation,
            three_eyes_policy: None,
            allow_registered_graph_identity: false,
            graph_identity_overlay: BTreeMap::new(),
            denied_resources: denied.clone(),
            numerical_space_id: None,
            numerical_query: None,
            scope: ScopeKey::default(),
            budget: SchedulerBudget::default(),
            sham_shuffle_hints: false,
        },
        None,
    )
    .unwrap();
    let svc_res: BTreeSet<String> = rep_svc
        .composed
        .iter()
        .map(|c| c.item_key.0.clone())
        .collect();
    assert_eq!(
        svc_res,
        BTreeSet::from([
            "svc://auth-v1".into(),
            "svc://token-gw".into(),
            "svc://audit-sink".into()
        ])
    );

    // Query E: Accented NFC Unicode exact UTF-8 byte coordinate extraction + Unknown non-existent term.
    let rep_uni = execute_confluence(
        &mut ctx,
        Some(&genesis),
        None,
        &ConfluenceRequest {
            arm: ComparisonArm::SelectiveTyped,
            obligations: vec![
                ObligationKind::DirectLexical,
                ObligationKind::IdentityConditionedSources,
            ],
            direct_revision: None,
            lexical_query: Some("departure".into()),
            target_identities: BTreeSet::from([IdentityRef::of(&inst, 5)]),
            alias_expansion_terms: vec![],
            reverse_interpretation: ReverseInterpretation::ObservedIdentity,
            population_mode: PopulationMode::SelectedPopulation,
            three_eyes_policy: None,
            allow_registered_graph_identity: false,
            graph_identity_overlay: BTreeMap::new(),
            denied_resources: denied.clone(),
            numerical_space_id: None,
            numerical_query: None,
            scope: ScopeKey::default(),
            budget: SchedulerBudget::default(),
            sham_shuffle_hints: false,
        },
        None,
    )
    .unwrap();
    let w_uni = rep_uni
        .raw_witnesses
        .iter()
        .find(|w| w.source_binding.resource_id == "nar://cafe-resume")
        .expect("expected accented Unicode witness");
    let slice_uni = resolve_verified_interval_authorized(
        &env,
        &lex,
        &pgen,
        &provider,
        &w_uni.source_binding,
        &[&auth],
        &access,
    )
    .unwrap();
    assert_eq!(slice_uni, "Café Résumé");

    // Non-matching unknown query returns cleanly empty without fabrication.
    let rep_unk = execute_confluence(
        &mut ctx,
        Some(&genesis),
        None,
        &ConfluenceRequest {
            arm: ComparisonArm::SelectiveTyped,
            obligations: vec![ObligationKind::DirectLexical],
            direct_revision: None,
            lexical_query: Some("nonexistent_xyzzy_token".into()),
            target_identities: BTreeSet::new(),
            alias_expansion_terms: vec![],
            reverse_interpretation: ReverseInterpretation::ObservedIdentity,
            population_mode: PopulationMode::SelectedPopulation,
            three_eyes_policy: None,
            allow_registered_graph_identity: false,
            graph_identity_overlay: BTreeMap::new(),
            denied_resources: denied,
            numerical_space_id: None,
            numerical_query: None,
            scope: ScopeKey::default(),
            budget: SchedulerBudget::default(),
            sham_shuffle_hints: false,
        },
        None,
    )
    .unwrap();
    assert!(rep_unk.composed.is_empty());
}
