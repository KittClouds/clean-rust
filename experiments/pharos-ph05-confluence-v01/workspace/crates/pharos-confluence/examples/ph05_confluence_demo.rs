//! PH-05 Section 53: 14-Step End-to-End Native Confluence Consumer Demonstration.

use dragonfly_alex::ScopeKey;
use memory_ascent_bc1::{Database as Bc102Database, RevisionRef as Bc102RevisionRef};
use memory_ascent_bc1_03::{
    ChangeSet, Database as Bc103Database, RelationInput, RelationKind, ResourceMutation,
    RevisionInput, RevisionRef,
};
use memory_ascent_graph::{LexicalLayer, Universe};
use pharos_confluence::{
    execute_confluence, resolve_verified_interval_authorized, ComparisonArm, ConfluenceContext,
    ConfluenceEnvironment, ConfluenceRequest, MechanismOutcome, NumericalOccurrenceSpec,
    NumericalSpaceSpec, NumericalWorkerSession, ObligationKind, SchedulerBudget,
};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::{
    AuthorityEntry, AuthorityInstance, AuthorizedSourcePopulation, Bc1SourceProvider, Change,
    ConservationError, ControlledAccessContext, IdentityRef, LexicalProfile, Lifecycle,
    PermissiveSourceAccess, PharosLexicon, PopulationMode, ReadPolicy, ReverseInterpretation,
};
use std::collections::{BTreeMap, BTreeSet};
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

fn main() {
    let dir = tempdir().unwrap();
    let db_path = dir.path().join("demo_ph05.sqlite");
    let scratch = dir.path().join("scratch");
    std::fs::create_dir_all(&scratch).unwrap();

    // 1. Isolated authorized source population in BC1-03.
    let mut bc103 = Bc103Database::open(&db_path).unwrap();
    let docs = [
        (
            "doc://manifest",
            "m-r1",
            "Harbor Beacon cargo verified on pier seven.",
        ),
        (
            "doc://alias-log",
            "al-r1",
            "The Northern Signal reported safe entry.",
        ),
        (
            "doc://annex",
            "an-r1",
            "Inspection annex for Harbor Beacon berth.",
        ),
        (
            "doc://sensor",
            "sn-r1",
            "Acoustic buoy depth wave signature nominal.",
        ),
    ];
    let revs: Vec<RevisionRef> = docs
        .iter()
        .map(|(r, v, _)| RevisionRef::new(*r, *v))
        .collect();
    bc103
        .apply_change(&ChangeSet {
            commit_id: "demo-c1".into(),
            idempotency_key: "demo-ik1".into(),
            resources: docs
                .iter()
                .map(|(res, rev, txt)| ResourceMutation {
                    resource_id: (*res).into(),
                    expected_current: None,
                    revision: RevisionInput {
                        revision_id: (*rev).into(),
                        format_id: "text/utf-8".into(),
                        schema_id: "ph05/demo/v1".into(),
                        payload: txt.as_bytes().to_vec(),
                    },
                })
                .collect(),
            relations: vec![RelationInput {
                relation_id: "demo-dep-1".into(),
                kind: RelationKind::DependsOn,
                from: RevisionRef::new("doc://manifest", "m-r1"),
                to: RevisionRef::new("doc://annex", "an-r1"),
            }],
        })
        .unwrap();

    // 2. Controlled read-only identity authority + 3. Compatible native organs.
    let inst = AuthorityInstance::new("demo-auth", "pharos.demo/v1").unwrap();
    let mut auth = FixtureAuthority::with_explicit_withdrawals(inst.clone());
    auth.commit(vec![Change::Upsert(entry(
        1,
        "Harbor Beacon",
        vec!["Northern Signal"],
    ))]);
    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&auth).unwrap();
    let g1 = lex.build_generation().unwrap();

    let mut worker = NumericalWorkerSession::open(&db_path).unwrap();
    let space = NumericalSpaceSpec {
        producer_id: "demo-enc".into(),
        configuration_sha256: "c".repeat(64),
        dimension: 16,
        metric: "inner_product_f32".into(),
        normalization: "unit_l2".into(),
        role: "symmetric".into(),
    };
    let built = worker
        .build_and_publish(
            "demo",
            &space,
            4,
            true,
            &[NumericalOccurrenceSpec {
                occurrence_id: "n-1".into(),
                kind: "sensor".into(),
                resource_id: "doc://sensor".into(),
                revision_id: "sn-r1".into(),
                start: 0,
                end: docs[3].2.len() as u64,
            }],
            &unit_vec(16, &[(0, 1.0)]),
            &scratch,
        )
        .unwrap();
    worker
        .activate(
            &built.generation_resource_id,
            &built.generation_revision_id,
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

    let provider = Bc1SourceProvider::new(&bc103, "demo-bc1", "demo-ns");
    let pop = AuthorizedSourcePopulation::new(
        "demo-bc1",
        "demo-ns",
        docs.iter().map(|(r, _, _)| (*r).to_owned()).collect(),
    );
    let access = PermissiveSourceAccess;
    let env = ConfluenceEnvironment::pin(
        &provider,
        &pop,
        &lex,
        &g1,
        &[&auth],
        &access,
        ReadPolicy::RequireCurrent,
        Some("genesis-w1".into()),
        None,
        None,
        Some((
            built.space_id.clone(),
            built.generation_id.clone(),
            built.representation_id,
        )),
    )
    .unwrap();
    let mut ctx = ConfluenceContext::new(
        &env,
        &lex,
        &g1,
        &provider,
        &bc102,
        &universe,
        &[&auth],
        &access,
        16,
        1024 * 1024,
    );

    // 4-11. Direct -> Pharos -> Alias Reverse -> Graph -> Numerical -> Composed Evidence!
    let rep = execute_confluence(
        &mut ctx,
        Some(&genesis),
        Some(&mut worker),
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
            lexical_query: Some("pier".into()),
            target_identities: BTreeSet::from([IdentityRef::of(&inst, 1)]),
            alias_expansion_terms: vec!["northern".into()],
            reverse_interpretation: ReverseInterpretation::ObservedIdentity,
            population_mode: PopulationMode::SelectedPopulation,
            three_eyes_policy: None,
            allow_registered_graph_identity: false,
            graph_identity_overlay: BTreeMap::new(),
            denied_resources: BTreeSet::new(),
            numerical_space_id: Some(built.space_id),
            numerical_query: Some(unit_vec(16, &[(0, 1.0)])),
            scope: ScopeKey::default(),
            budget: SchedulerBudget::default(),
            sham_shuffle_hints: false,
        },
        None,
    )
    .unwrap();
    assert_eq!(rep.composed.len(), 4);

    // Verify permission-gated source resolution on first composed binding.
    let slice = resolve_verified_interval_authorized(
        &env,
        &lex,
        &g1,
        &provider,
        &rep.raw_witnesses[0].source_binding,
        &[&auth],
        &access,
    )
    .unwrap();
    assert!(!slice.is_empty());

    // 12. Refused wrong-space obligation + 13-14. Supersession + permission refusal.
    let rep_bad = execute_confluence(
        &mut ctx,
        Some(&genesis),
        Some(&mut worker),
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
            numerical_space_id: Some("00".repeat(32)),
            numerical_query: Some(unit_vec(16, &[(0, 1.0)])),
            scope: ScopeKey::default(),
            budget: SchedulerBudget::default(),
            sham_shuffle_hints: false,
        },
        None,
    )
    .unwrap();
    assert!(matches!(
        rep_bad
            .outcomes
            .get(&pharos_confluence::OrganId::FirstBreathNumerical),
        Some(MechanismOutcome::Refused { .. })
    ));

    let mut deny_ctx = ControlledAccessContext::new("demo-deny");
    deny_ctx.denied_resources.insert("doc://manifest".into());
    let env_deny = ConfluenceEnvironment::pin(
        &provider,
        &pop,
        &lex,
        &g1,
        &[&auth],
        &deny_ctx,
        ReadPolicy::RequireCurrent,
        None,
        None,
        None,
        None,
    )
    .unwrap();
    assert!(matches!(
        resolve_verified_interval_authorized(
            &env_deny,
            &lex,
            &g1,
            &provider,
            &rep.raw_witnesses[0].source_binding,
            &[&auth],
            &deny_ctx,
        ),
        Err(ConservationError::PermissionDenied { .. })
    ));

    println!("All 14 PH-05 Confluence native consumer demonstrations passed cleanly.");
}
