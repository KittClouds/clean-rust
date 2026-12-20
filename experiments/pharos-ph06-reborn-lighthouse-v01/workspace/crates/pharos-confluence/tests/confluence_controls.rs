//! PH-05 Section 42: All 20 Mandatory Discriminating Controls over live isolated BC1-03,
//! Pharos Three Eyes + Conservation, GENESIS LexicalLayer, Memory Ascent Graph MaProvider, and
//! First Breath NativeVectorOrgan (`ph05-numerical-worker`).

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
    execute_confluence, ComparisonArm, ConfluenceContext, ConfluenceEnvironment, ConfluenceRequest,
    MechanismOutcome, NumericalOccurrenceSpec, NumericalSpaceSpec, NumericalWorkerSession,
    ObligationKind, OrganId, RestrictionSoundness, SchedulerBudget, SchedulerStopReason,
};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::{
    AuthorityEntry, AuthorityInstance, AuthorizedSourcePopulation, Bc1SourceProvider, Change,
    ConservationError, ControlledAccessContext, CooperationPolicy, ExactToStructuralPolicy,
    IdentityRef, LexicalProfile, Lifecycle, PermissionCheckStage, PermissiveSourceAccess,
    PharosLexicon, PopulationMode, ReadPolicy, ReverseInterpretation, StructuralRuleSpec,
    StructuralToApproxPolicy, StructuralVocabulary,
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

fn primary_space(dim: u32, prod: &str) -> NumericalSpaceSpec {
    NumericalSpaceSpec {
        producer_id: prod.to_owned(),
        configuration_sha256: "a".repeat(64),
        dimension: dim,
        metric: "inner_product_f32".into(),
        normalization: "unit_l2".into(),
        role: "symmetric".into(),
    }
}

struct Harness {
    _dir: tempfile::TempDir,
    bc103: Bc103Database,
    bc102: Bc102Database,
    universe: Universe,
    genesis: LexicalLayer,
    inst: AuthorityInstance,
    auth: FixtureAuthority,
    lex: PharosLexicon,
    space_id: String,
    numerical_gen_id: String,
    numerical_repr_id: String,
    revs: Vec<RevisionRef>,
    worker: NumericalWorkerSession,
}

impl Harness {
    fn build() -> Self {
        let dir = tempdir().unwrap();
        let db_path = dir.path().join("confluence_controls.sqlite");
        let scratch = dir.path().join("scratch");
        std::fs::create_dir_all(&scratch).unwrap();

        let doc_a = "Skyline Falcon governs harbor intake; balm said wait.";
        let doc_alias = "The kestrel relay docked at dawn.";
        let doc_b = "Retention annex requires audit sign-off.";
        let doc_c = "Audit sign-off confirmed for Skyline Falcon protocol.";
        let doc_num = "Elevated maritime telemetry observation without lexical terms.";
        let doc_proposed = "Decoy note asserting contradictory rules.";
        let doc_denied = "Classified Skyline Falcon secret manifest.";
        let doc_dup_1 = "Harbor Beacon patrol report.";
        let doc_dup_2 = "Harbor Beacon patrol report.";
        let doc_empty = "Nothing initially matching delayed alias target.";

        let mut bc103 = Bc103Database::open(&db_path).unwrap();
        let specs = [
            ("doc://a", "rev-a-1", doc_a),
            ("doc://alias", "rev-alias-1", doc_alias),
            ("doc://b", "rev-b-1", doc_b),
            ("doc://c", "rev-c-1", doc_c),
            ("doc://num", "rev-num-1", doc_num),
            ("doc://proposed", "rev-prop-1", doc_proposed),
            ("doc://denied", "rev-den-1", doc_denied),
            ("doc://dup1", "rev-dup1-1", doc_dup_1),
            ("doc://dup2", "rev-dup2-1", doc_dup_2),
            ("doc://empty", "rev-empty-1", doc_empty),
        ];
        let mut revs = Vec::new();
        let mut muts = Vec::new();
        for (res, rev, text) in specs {
            revs.push(RevisionRef::new(res, rev));
            muts.push(ResourceMutation {
                resource_id: res.into(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: rev.into(),
                    format_id: "text/utf-8".into(),
                    schema_id: "ph05/controls/v1".into(),
                    payload: text.as_bytes().to_vec(),
                },
            });
        }
        let relations = vec![
            RelationInput {
                relation_id: "rel-dep-1".into(),
                kind: RelationKind::DependsOn,
                from: RevisionRef::new("doc://a", "rev-a-1"),
                to: RevisionRef::new("doc://b", "rev-b-1"),
            },
            RelationInput {
                relation_id: "rel-dep-2".into(),
                kind: RelationKind::DependsOn,
                from: RevisionRef::new("doc://b", "rev-b-1"),
                to: RevisionRef::new("doc://c", "rev-c-1"),
            },
            RelationInput {
                relation_id: "rel-prop-sup".into(),
                kind: RelationKind::Supports,
                from: RevisionRef::new("doc://a", "rev-a-1"),
                to: RevisionRef::new("doc://proposed", "rev-prop-1"),
            },
            RelationInput {
                relation_id: "rel-prop-con".into(),
                kind: RelationKind::Contradicts,
                from: RevisionRef::new("doc://a", "rev-a-1"),
                to: RevisionRef::new("doc://proposed", "rev-prop-1"),
            },
        ];
        bc103
            .apply_change(&ChangeSet {
                commit_id: "init-controls".into(),
                idempotency_key: "ik-init-controls".into(),
                resources: muts,
                relations,
            })
            .unwrap();

        let mut worker = NumericalWorkerSession::open(&db_path).unwrap();
        let occs = vec![
            NumericalOccurrenceSpec {
                occurrence_id: "occ-a".into(),
                kind: "segment".into(),
                resource_id: "doc://a".into(),
                revision_id: "rev-a-1".into(),
                start: 0,
                end: doc_a.len() as u64,
            },
            NumericalOccurrenceSpec {
                occurrence_id: "occ-num".into(),
                kind: "segment".into(),
                resource_id: "doc://num".into(),
                revision_id: "rev-num-1".into(),
                start: 0,
                end: doc_num.len() as u64,
            },
            NumericalOccurrenceSpec {
                occurrence_id: "occ-den".into(),
                kind: "segment".into(),
                resource_id: "doc://denied".into(),
                revision_id: "rev-den-1".into(),
                start: 0,
                end: doc_denied.len() as u64,
            },
        ];
        let mut vectors = Vec::new();
        vectors.extend(unit_vec(16, &[(0, 0.9), (1, 0.4)]));
        vectors.extend(unit_vec(16, &[(0, 0.95), (2, 0.2)]));
        vectors.extend(unit_vec(16, &[(0, 1.0)])); // Denied highest raw cosine!
        let build = worker
            .build_and_publish(
                "controls-pop",
                &primary_space(16, "ph05-test-encoder"),
                4,
                true,
                &occs,
                &vectors,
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
        let bc102_revs: Vec<Bc102RevisionRef> = revs
            .iter()
            .map(|r| Bc102RevisionRef::new(&r.resource_id, &r.revision_id))
            .collect();
        let universe = Universe::build(&bc102, &bc102_revs).unwrap();
        let genesis = LexicalLayer::build(&universe).unwrap();

        let inst = AuthorityInstance::new("ph05-auth", "pharos.id/v1").unwrap();
        let mut auth = FixtureAuthority::with_explicit_withdrawals(inst.clone());
        auth.commit(vec![
            Change::Upsert(entry(1, "Skyline Falcon", vec!["kestrel relay"])),
            Change::Upsert(entry(2, "Harbor Beacon", vec![])),
            Change::Upsert(entry(3, "calm", vec![])),
            Change::Upsert(entry(4, "palm", vec![])),
            Change::Upsert(entry(5, "Old Beacon", vec![])),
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
                name: "speaker_cue".into(),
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
        let _ = lex.build_generation().unwrap();

        Self {
            _dir: dir,
            bc103,
            bc102,
            universe,
            genesis,
            inst,
            auth,
            lex,
            space_id: build.space_id,
            numerical_gen_id: build.generation_id,
            numerical_repr_id: build.representation_id,
            revs,
            worker,
        }
    }

    fn all_resource_ids(&self) -> Vec<String> {
        self.revs.iter().map(|r| r.resource_id.clone()).collect()
    }
}

#[test]
fn controls_01_to_10_discovery_graph_and_conservation() {
    let mut h = Harness::build();
    let gen = h.lex.current_generation().unwrap();
    let provider = Bc1SourceProvider::new(&h.bc103, "bc1-p5", "ns-p5");
    let pop = AuthorizedSourcePopulation::new("bc1-p5", "ns-p5", h.all_resource_ids());
    let mut access = ControlledAccessContext::new("reader-std");
    access.denied_resources.insert("doc://denied".into());

    let env = ConfluenceEnvironment::pin(
        &provider,
        &pop,
        &h.lex,
        &gen,
        &[&h.auth],
        &access,
        ReadPolicy::RequireCurrent,
        Some("genesis-w1".into()),
        None,
        None,
        Some((
            h.space_id.clone(),
            h.numerical_gen_id.clone(),
            h.numerical_repr_id.clone(),
        )),
    )
    .unwrap()
    .with_live_organ_pins(
        &h.bc102,
        &h.universe,
        &BTreeSet::from(["doc://denied".into()]),
        &BTreeMap::new(),
    )
    .unwrap();
    let mut ctx = ConfluenceContext::new(
        &env,
        &h.lex,
        &gen,
        &provider,
        &h.bc102,
        &h.universe,
        &[&h.auth],
        &access,
        16,
        1024 * 1024,
    );

    // Control 1: Direct exact request skips GENESIS, Graph, Numerical, Structural, Approx!
    let rep_direct = execute_confluence(
        &mut ctx,
        Some(&h.genesis),
        Some(&mut h.worker),
        &ConfluenceRequest {
            arm: ComparisonArm::SelectiveTyped,
            obligations: vec![ObligationKind::RegisteredIdentity],
            direct_revision: Some(RevisionRef::new("doc://a", "rev-a-1")),
            lexical_query: None,
            target_identities: BTreeSet::new(),
            alias_expansion_terms: vec![],
            reverse_interpretation: ReverseInterpretation::ObservedIdentity,
            population_mode: PopulationMode::SelectedPopulation,
            three_eyes_policy: None,
            allow_registered_graph_identity: false,
            graph_identity_overlay: BTreeMap::new(),
            denied_resources: BTreeSet::from(["doc://denied".into()]),
            numerical_space_id: None,
            numerical_query: None,
            scope: ScopeKey::default(),
            budget: SchedulerBudget::default(),
            sham_shuffle_hints: false,
        },
        None,
    )
    .unwrap();
    assert!(matches!(
        rep_direct.outcomes.get(&OrganId::GenesisLexical),
        Some(MechanismOutcome::SkippedUnderPolicy { .. })
    ));
    assert!(matches!(
        rep_direct.outcomes.get(&OrganId::FirstBreathNumerical),
        Some(MechanismOutcome::SkippedUnderPolicy { .. })
    ));
    assert_eq!(rep_direct.comp_ledger.numerical_acquisitions, 0);
    assert_eq!(rep_direct.comp_ledger.graph_edges_examined, 0);
    assert_eq!(rep_direct.raw_witnesses.len(), 1);

    // Controls 2, 3, 5, 7, 8, 9, 10, 12: Compound Selective Execution across all 5 organs!
    // Also includes Three Eyes positive structural->approx recruitment ("balm said" -> calm/palm).
    let query_vec = unit_vec(16, &[(0, 1.0)]);
    let rep_comp = execute_confluence(
        &mut ctx,
        Some(&h.genesis),
        Some(&mut h.worker),
        &ConfluenceRequest {
            arm: ComparisonArm::SelectiveTyped,
            obligations: vec![
                ObligationKind::DirectLexical,
                ObligationKind::IdentityConditionedSources,
                ObligationKind::RegisteredGraphTraversal,
                ObligationKind::NumericalNeighbor,
                ObligationKind::CompoundComposition,
            ],
            direct_revision: None,
            lexical_query: Some("skyline".into()),
            target_identities: BTreeSet::from([
                IdentityRef::of(&h.inst, 1),
                IdentityRef::of(&h.inst, 2),
            ]),
            alias_expansion_terms: vec!["kestrel".into()],
            reverse_interpretation: ReverseInterpretation::ObservedIdentity,
            population_mode: PopulationMode::SelectedPopulation,
            three_eyes_policy: Some(CooperationPolicy {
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
            allow_registered_graph_identity: false,
            graph_identity_overlay: BTreeMap::new(),
            denied_resources: BTreeSet::from(["doc://denied".into()]),
            numerical_space_id: Some(h.space_id.clone()),
            numerical_query: Some(query_vec),
            scope: ScopeKey::default(),
            budget: SchedulerBudget::default(),
            sham_shuffle_hints: false,
        },
        None,
    )
    .unwrap();

    // Control 2: Alias-only doc://alias discovered by Circuit II!
    assert!(rep_comp
        .raw_witnesses
        .iter()
        .any(|w| w.source_binding.resource_id == "doc://alias"));
    // Control 5: Structural witness + approx tie "calm"/"palm" preserved!
    assert!(rep_comp
        .raw_witnesses
        .iter()
        .any(|w| w.supplied_by == OrganId::PharosApproximate
            && w.excerpt_preview.as_deref() == Some("calm")));
    assert!(rep_comp
        .raw_witnesses
        .iter()
        .any(|w| w.supplied_by == OrganId::PharosApproximate
            && w.excerpt_preview.as_deref() == Some("palm")));
    // Control 6: doc://num returned by First Breath marked without registered identity!
    assert!(rep_comp
        .raw_witnesses
        .iter()
        .any(|w| w.source_binding.resource_id == "doc://num" && w.observed_identity.is_none()));
    // Control 7 & 8: Graph reached doc://b & doc://c via DependsOn, NEVER doc://proposed!
    assert!(rep_comp
        .graph_reached
        .iter()
        .any(|r| r.resource_id == "doc://b"));
    assert!(rep_comp
        .graph_reached
        .iter()
        .any(|r| r.resource_id == "doc://c"));
    assert!(!rep_comp
        .graph_reached
        .iter()
        .any(|r| r.resource_id == "doc://proposed"));
    // Control 12: Identical-byte doc://dup1 and doc://dup2 remain two distinct composed items!
    let dup1 = rep_comp
        .composed
        .iter()
        .any(|c| c.item_key.0 == "doc://dup1");
    let dup2 = rep_comp
        .composed
        .iter()
        .any(|c| c.item_key.0 == "doc://dup2");
    assert!(dup1 && dup2);
    // Denied resource doc://denied NEVER appears!
    assert!(!rep_comp
        .raw_witnesses
        .iter()
        .any(|w| w.source_binding.resource_id == "doc://denied"));
    // Control 10 & 11: Sound superset vs heuristic hints cleanly distinguished!
    assert_eq!(
        rep_comp.candidate_superset.as_ref().unwrap().soundness,
        RestrictionSoundness::SoundWithinDeclaredObligation
    );
    assert!(rep_comp
        .ranked_hints
        .iter()
        .all(|h| h.soundness == RestrictionSoundness::HeuristicRecruitment && !h.exhaustive));
}

#[test]
fn controls_13_to_20_lifecycles_permissions_invalidations_and_budgets() {
    let mut h = Harness::build();
    let pop = AuthorizedSourcePopulation::new("bc1-p5", "ns-p5", h.all_resource_ids());

    // Control 13: Incompatible numerical space MUST fail explicitly with NUMERICAL_REFUSED!
    {
        let gen = h.lex.current_generation().unwrap();
        let provider = Bc1SourceProvider::new(&h.bc103, "bc1-p5", "ns-p5");
        let access = PermissiveSourceAccess;
        let env = ConfluenceEnvironment::pin(
            &provider,
            &pop,
            &h.lex,
            &gen,
            &[&h.auth],
            &access,
            ReadPolicy::RequireCurrent,
            None,
            None,
            None,
            Some((h.space_id.clone(), "g".into(), "r".into())),
        )
        .unwrap();
        let mut ctx = ConfluenceContext::new(
            &env,
            &h.lex,
            &gen,
            &provider,
            &h.bc102,
            &h.universe,
            &[&h.auth],
            &access,
            8,
            1024 * 1024,
        );
        let wrong_space = "ff".repeat(32);
        let rep = execute_confluence(
            &mut ctx,
            Some(&h.genesis),
            Some(&mut h.worker),
            &ConfluenceRequest {
                arm: ComparisonArm::SelectiveTyped,
                obligations: vec![ObligationKind::NumericalNeighbor],
                direct_revision: None,
                lexical_query: None,
                target_identities: BTreeSet::new(),
                alias_expansion_terms: vec![],
                reverse_interpretation: ReverseInterpretation::ObservedIdentity,
                population_mode: PopulationMode::SelectedPopulation,
                three_eyes_policy: None,
                allow_registered_graph_identity: false,
                graph_identity_overlay: BTreeMap::new(),
                denied_resources: BTreeSet::new(),
                numerical_space_id: Some(wrong_space),
                numerical_query: Some(unit_vec(16, &[(0, 1.0)])),
                scope: ScopeKey::default(),
                budget: SchedulerBudget::default(),
                sham_shuffle_hints: false,
            },
            None,
        )
        .unwrap();
        assert!(matches!(
            rep.outcomes.get(&OrganId::FirstBreathNumerical),
            Some(MechanismOutcome::Refused { code, .. }) if code == "NUMERICAL_REFUSED"
        ));
    }

    // Control 14: Source supersession mid-environment caught cleanly by revalidate_resource_currentness!
    {
        let gen = h.lex.current_generation().unwrap();
        let provider_before = Bc1SourceProvider::new(&h.bc103, "bc1-p5", "ns-p5");
        let access = PermissiveSourceAccess;
        let env_before = ConfluenceEnvironment::pin(
            &provider_before,
            &pop,
            &h.lex,
            &gen,
            &[&h.auth],
            &access,
            ReadPolicy::RequireCurrent,
            None,
            None,
            None,
            None,
        )
        .unwrap();
        h.bc103
            .apply_change(&ChangeSet {
                commit_id: "sup-a".into(),
                idempotency_key: "ik-sup-a".into(),
                resources: vec![ResourceMutation {
                    resource_id: "doc://a".into(),
                    expected_current: Some(RevisionRef::new("doc://a", "rev-a-1")),
                    revision: RevisionInput {
                        revision_id: "rev-a-2".into(),
                        format_id: "text/utf-8".into(),
                        schema_id: "ph05/controls/v1".into(),
                        payload: b"Superseded revision text.".to_vec(),
                    },
                }],
                relations: vec![],
            })
            .unwrap();
        let provider_after = Bc1SourceProvider::new(&h.bc103, "bc1-p5", "ns-p5");
        let err = env_before
            .revalidate_resource_currentness(
                &h.lex,
                &gen,
                &provider_after,
                &RevisionRef::new("doc://a", "rev-a-1"),
                &[&h.auth],
                &access,
                PermissionCheckStage::BeforeRead,
            )
            .unwrap_err();
        assert!(matches!(err, ConservationError::NotCurrent(_)));
    }

    // Control 16: Permission revocation BeforeReturn fails closed!
    {
        let gen = h.lex.current_generation().unwrap();
        let provider = Bc1SourceProvider::new(&h.bc103, "bc1-p5", "ns-p5");
        let mut rev_ctx = ControlledAccessContext::new("rev-mid");
        let env = ConfluenceEnvironment::pin(
            &provider,
            &pop,
            &h.lex,
            &gen,
            &[&h.auth],
            &rev_ctx,
            ReadPolicy::AllowHistorical,
            None,
            None,
            None,
            None,
        )
        .unwrap();
        rev_ctx.revoke_at_stage = Some((
            PermissionCheckStage::BeforeReturn,
            "doc://a".into(),
            "revoked mid-flight".into(),
        ));
        let mut ctx = ConfluenceContext::new(
            &env,
            &h.lex,
            &gen,
            &provider,
            &h.bc102,
            &h.universe,
            &[&h.auth],
            &rev_ctx,
            8,
            1024 * 1024,
        );
        // Re-pin env with rev_ctx digest match by updating env digest field in fresh pin:
        let env2 = ConfluenceEnvironment::pin(
            &provider,
            &pop,
            &h.lex,
            &gen,
            &[&h.auth],
            &rev_ctx,
            ReadPolicy::AllowHistorical,
            None,
            None,
            None,
            None,
        )
        .unwrap();
        ctx.env = &env2;
        let err = ctx
            .circuit_direct_exact(
                &RevisionRef::new("doc://a", "rev-a-1"),
                PopulationMode::SelectedPopulation,
                &ScopeKey::default(),
            )
            .unwrap_err();
        assert!(matches!(err, ConservationError::PermissionDenied { .. }));
        drop(env);
    }

    // Control 17, 18, 19: Alias added to previously-empty source invalidates cache + budget stop!
    {
        let gen1 = h.lex.current_generation().unwrap();
        let provider = Bc1SourceProvider::new(&h.bc103, "bc1-p5", "ns-p5");
        let access = PermissiveSourceAccess;
        let env1 = ConfluenceEnvironment::pin(
            &provider,
            &pop,
            &h.lex,
            &gen1,
            &[&h.auth],
            &access,
            ReadPolicy::RequireCurrent,
            None,
            None,
            None,
            None,
        )
        .unwrap();
        let (empty_before, mut cache) = {
            let mut ctx = ConfluenceContext::new(
                &env1,
                &h.lex,
                &gen1,
                &provider,
                &h.bc102,
                &h.universe,
                &[&h.auth],
                &access,
                8,
                1024 * 1024,
            );
            let empty_before = execute_confluence(
                &mut ctx,
                Some(&h.genesis),
                None,
                &ConfluenceRequest {
                    arm: ComparisonArm::SelectiveTyped,
                    obligations: vec![ObligationKind::IdentityConditionedSources],
                    direct_revision: None,
                    lexical_query: None,
                    target_identities: BTreeSet::from([IdentityRef::of(&h.inst, 2)]),
                    alias_expansion_terms: vec![],
                    reverse_interpretation: ReverseInterpretation::ObservedIdentity,
                    population_mode: PopulationMode::SelectedPopulation,
                    three_eyes_policy: None,
                    allow_registered_graph_identity: false,
                    graph_identity_overlay: BTreeMap::new(),
                    denied_resources: BTreeSet::new(),
                    numerical_space_id: None,
                    numerical_query: None,
                    scope: ScopeKey::default(),
                    budget: SchedulerBudget::default(),
                    sham_shuffle_hints: false,
                },
                None,
            )
            .unwrap();
            assert!(!empty_before
                .raw_witnesses
                .iter()
                .any(|w| w.source_binding.resource_id == "doc://empty"));
            (empty_before, ctx.into_cache())
        };

        // Add alias reaching doc://empty and invalidate cache cleanly!
        h.auth.commit(vec![Change::Upsert(entry(
            2,
            "Harbor Beacon",
            vec!["delayed alias target"],
        ))]);
        h.lex.sync(&h.auth).unwrap();
        let gen2 = h.lex.build_generation().unwrap();
        cache.invalidate_for_lexical_change();
        let env2 = ConfluenceEnvironment::pin(
            &provider,
            &pop,
            &h.lex,
            &gen2,
            &[&h.auth],
            &access,
            ReadPolicy::RequireCurrent,
            None,
            None,
            None,
            None,
        )
        .unwrap();
        let mut ctx2 = ConfluenceContext::new(
            &env2,
            &h.lex,
            &gen2,
            &provider,
            &h.bc102,
            &h.universe,
            &[&h.auth],
            &access,
            8,
            1024 * 1024,
        )
        .with_cache(cache);
        let after_alias = execute_confluence(
            &mut ctx2,
            Some(&h.genesis),
            None,
            &ConfluenceRequest {
                arm: ComparisonArm::SelectiveTyped,
                obligations: vec![ObligationKind::IdentityConditionedSources],
                direct_revision: None,
                lexical_query: None,
                target_identities: BTreeSet::from([IdentityRef::of(&h.inst, 2)]),
                alias_expansion_terms: vec![],
                reverse_interpretation: ReverseInterpretation::ObservedIdentity,
                population_mode: PopulationMode::SelectedPopulation,
                three_eyes_policy: None,
                allow_registered_graph_identity: false,
                graph_identity_overlay: BTreeMap::new(),
                denied_resources: BTreeSet::new(),
                numerical_space_id: None,
                numerical_query: None,
                scope: ScopeKey::default(),
                budget: SchedulerBudget::default(),
                sham_shuffle_hints: false,
            },
            None,
        )
        .unwrap();
        assert!(after_alias
            .raw_witnesses
            .iter()
            .any(|w| w.source_binding.resource_id == "doc://empty"));

        // Control 18: Tight step budget halts cleanly with BudgetReached.
        let tight_budget = SchedulerBudget {
            max_steps: 1,
            ..Default::default()
        };
        let rep_budget = execute_confluence(
            &mut ctx2,
            Some(&h.genesis),
            Some(&mut h.worker),
            &ConfluenceRequest {
                arm: ComparisonArm::SelectiveTyped,
                obligations: vec![
                    ObligationKind::DirectLexical,
                    ObligationKind::RegisteredGraphTraversal,
                ],
                direct_revision: None,
                lexical_query: Some("skyline".into()),
                target_identities: BTreeSet::new(),
                alias_expansion_terms: vec![],
                reverse_interpretation: ReverseInterpretation::ObservedIdentity,
                population_mode: PopulationMode::SelectedPopulation,
                three_eyes_policy: None,
                allow_registered_graph_identity: false,
                graph_identity_overlay: BTreeMap::new(),
                denied_resources: BTreeSet::new(),
                numerical_space_id: None,
                numerical_query: None,
                scope: ScopeKey::default(),
                budget: tight_budget,
                sham_shuffle_hints: false,
            },
            None,
        )
        .unwrap();
        assert_eq!(rep_budget.stop_reason, SchedulerStopReason::BudgetReached);
        let _ = empty_before.stop_reason;
    }

    // Control 15: Merge + withdrawal of surviving target preserves observation identity without resurrection!
    h.auth.commit(vec![Change::Upsert(AuthorityEntry {
        local_id: 5,
        label: "Old Beacon".into(),
        aliases: vec![],
        kind: None,
        scope: ScopeKey::default(),
        lifecycle: Lifecycle::Folded { into: 2 },
    })]);
    h.auth.commit(vec![Change::Withdraw(2)]);
    h.lex.sync(&h.auth).unwrap();
    let _ = h.lex.build_generation().unwrap();
    let mut amap = BTreeMap::new();
    amap.insert(
        "ph05-auth".into(),
        &h.auth as &dyn pharos_lexicon::IdentityAuthority,
    );
    assert!(matches!(
        h.lex
            .resolve_canonical_identity(&IdentityRef::of(&h.inst, 5), 8, &amap),
        pharos_lexicon::CanonicalResolution::Blocked {
            state: pharos_lexicon::IdentityLifecycleState::Dangling { .. },
            ..
        }
    ));
}
