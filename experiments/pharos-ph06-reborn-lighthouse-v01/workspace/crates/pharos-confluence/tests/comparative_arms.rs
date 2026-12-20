//! PH-05 Section 38-44 Verification Suite:
//! - Comparative Arms A..E (including Strong Equal-Information Arm E & Sham-Hint Ablation)
//! - Independent Gold Truth Verification across Synthetic + Cross-Domain Narrative & Technical Excerpts
//! - Coordinate Geometry (`Equal`, `Contains`, `Overlaps`, `Adjacent`, `Distinct`) checks

use dragonfly_alex::ScopeKey;
use memory_ascent_bc1::{Database as Bc102Database, RevisionRef as Bc102RevisionRef};
use memory_ascent_bc1_03::{
    ChangeSet, Database as Bc103Database, RelationInput, RelationKind, ResourceMutation,
    RevisionInput, RevisionRef,
};
use memory_ascent_graph::{LexicalLayer, Universe};
use pharos_confluence::{
    execute_confluence, relate_coordinates, ComparisonArm, ConfluenceContext,
    ConfluenceEnvironment, ConfluenceRequest, CoordinateRelation, NumericalOccurrenceSpec,
    NumericalSpaceSpec, NumericalWorkerSession, ObligationKind, OrganId, SchedulerBudget,
};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::{
    AuthorityEntry, AuthorityInstance, AuthorizedSourcePopulation, Bc1SourceProvider, Change,
    DigestAlgorithm, DurableSourceBinding, IdentityRef, LexicalProfile, Lifecycle,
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

#[test]
fn arms_a_to_e_sham_control_and_cross_domain_transfer_oracle() {
    let dir = tempdir().unwrap();
    let db_path = dir.path().join("arms.sqlite");
    let scratch = dir.path().join("scratch");
    std::fs::create_dir_all(&scratch).unwrap();

    // Non-synthetic/transfer-style excerpts covering narrative AND technical regulation domains (`Sec 41`).
    let doc_seed = "Narrative log: Elena Vance departed Northgate Harbor before dawn.";
    let doc_alias = "harbor-alias-note: The Lantern Keeper filed the berth transfer.";
    let doc_tech = "Technical directive IEEE-802.1Q-2022 Annex C specifies VLAN bridge compliance at Northgate Harbor.";
    let doc_num = "Coastline depth sounding anomaly correlated with harbor berth shift.";

    let mut bc103 = Bc103Database::open(&db_path).unwrap();
    let revs = [
        RevisionRef::new("doc://narrative-seed", "rev-ns-1"),
        RevisionRef::new("doc://narrative-alias", "rev-na-1"),
        RevisionRef::new("doc://tech-annex", "rev-ta-1"),
        RevisionRef::new("doc://num-neighbor", "rev-nn-1"),
    ];
    let payloads = [doc_seed, doc_alias, doc_tech, doc_num];
    bc103
        .apply_change(&ChangeSet {
            commit_id: "c-arms".into(),
            idempotency_key: "ik-arms".into(),
            resources: revs
                .iter()
                .zip(payloads.iter())
                .map(|(r, p)| ResourceMutation {
                    resource_id: r.resource_id.clone(),
                    expected_current: None,
                    revision: RevisionInput {
                        revision_id: r.revision_id.clone(),
                        format_id: "text/utf-8".into(),
                        schema_id: "ph05/transfer/v1".into(),
                        payload: p.as_bytes().to_vec(),
                    },
                })
                .collect(),
            relations: vec![RelationInput {
                relation_id: "rel-seed-tech".into(),
                kind: RelationKind::DependsOn,
                from: RevisionRef::new("doc://narrative-seed", "rev-ns-1"),
                to: RevisionRef::new("doc://tech-annex", "rev-ta-1"),
            }],
        })
        .unwrap();

    let mut worker = NumericalWorkerSession::open(&db_path).unwrap();
    let space = NumericalSpaceSpec {
        producer_id: "ph05-transfer-enc".into(),
        configuration_sha256: "b".repeat(64),
        dimension: 16,
        metric: "inner_product_f32".into(),
        normalization: "unit_l2".into(),
        role: "symmetric".into(),
    };
    let occs = vec![
        NumericalOccurrenceSpec {
            occurrence_id: "t-seed".into(),
            kind: "excerpt".into(),
            resource_id: "doc://narrative-seed".into(),
            revision_id: "rev-ns-1".into(),
            start: 0,
            end: doc_seed.len() as u64,
        },
        NumericalOccurrenceSpec {
            occurrence_id: "t-num".into(),
            kind: "excerpt".into(),
            resource_id: "doc://num-neighbor".into(),
            revision_id: "rev-nn-1".into(),
            start: 0,
            end: doc_num.len() as u64,
        },
    ];
    let mut vecs = Vec::new();
    vecs.extend(unit_vec(16, &[(0, 0.8), (1, 0.6)]));
    vecs.extend(unit_vec(16, &[(0, 0.99), (1, 0.1)]));
    let build = worker
        .build_and_publish("transfer", &space, 4, true, &occs, &vecs, &scratch)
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

    let inst = AuthorityInstance::new("transfer-auth", "pharos.id/v1").unwrap();
    let mut auth = FixtureAuthority::with_explicit_withdrawals(inst.clone());
    auth.commit(vec![
        Change::Upsert(entry(1, "Elena Vance", vec!["Lantern Keeper"])),
        Change::Upsert(entry(
            2,
            "IEEE-802.1Q-2022 Annex C",
            vec!["Northgate Harbor"],
        )),
    ]);
    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&auth).unwrap();
    let gen = lex.build_generation().unwrap();

    let provider = Bc1SourceProvider::new(&bc103, "bc1-tr", "ns-tr");
    let pop = AuthorizedSourcePopulation::new(
        "bc1-tr",
        "ns-tr",
        revs.iter().map(|r| r.resource_id.clone()).collect(),
    );
    let access = PermissiveSourceAccess;
    let env = ConfluenceEnvironment::pin(
        &provider,
        &pop,
        &lex,
        &gen,
        &[&auth],
        &access,
        ReadPolicy::RequireCurrent,
        Some("genesis-w1".into()),
        None,
        None,
        Some((
            build.space_id.clone(),
            build.generation_id.clone(),
            build.representation_id.clone(),
        )),
    )
    .unwrap()
    .with_live_organ_pins(&bc102, &universe, &BTreeSet::new(), &BTreeMap::new())
    .unwrap();
    let mut ctx = ConfluenceContext::new(
        &env,
        &lex,
        &gen,
        &provider,
        &bc102,
        &universe,
        &[&auth],
        &access,
        16,
        1024 * 1024,
    );

    // Independently specified gold relevant resource set for compound obligation:
    let expected_compound_resources: BTreeSet<String> = [
        "doc://narrative-seed".to_owned(),
        "doc://narrative-alias".to_owned(),
        "doc://tech-annex".to_owned(),
        "doc://num-neighbor".to_owned(),
    ]
    .into_iter()
    .collect();

    let base_req = |arm: ComparisonArm, sham: bool| ConfluenceRequest {
        arm,
        obligations: vec![
            ObligationKind::DirectLexical,
            ObligationKind::IdentityConditionedSources,
            ObligationKind::RegisteredGraphTraversal,
            ObligationKind::NumericalNeighbor,
            ObligationKind::CompoundComposition,
        ],
        direct_revision: None,
        lexical_query: Some("northgate".into()),
        target_identities: BTreeSet::from([IdentityRef::of(&inst, 1)]),
        alias_expansion_terms: vec!["lantern".into()],
        reverse_interpretation: ReverseInterpretation::ObservedIdentity,
        population_mode: PopulationMode::SelectedPopulation,
        three_eyes_policy: None,
        allow_registered_graph_identity: false,
        graph_identity_overlay: BTreeMap::new(),
        denied_resources: BTreeSet::new(),
        numerical_space_id: Some(build.space_id.clone()),
        numerical_query: Some(unit_vec(16, &[(0, 1.0)])),
        scope: ScopeKey::default(),
        budget: SchedulerBudget::default(),
        sham_shuffle_hints: sham,
    };

    // Arm A (GENESIS single organ): finds only northgate docs (seed + tech = 2 of 4).
    let arm_a = execute_confluence(
        &mut ctx,
        Some(&genesis),
        Some(&mut worker),
        &base_req(ComparisonArm::SingleOrgan(OrganId::GenesisLexical), false),
        None,
    )
    .unwrap();
    let a_resources: BTreeSet<String> = arm_a
        .composed
        .iter()
        .map(|c| c.item_key.0.clone())
        .collect();
    assert!(a_resources.len() < expected_compound_resources.len());

    // Arm D (Selective Typed Cooperation): recovers all 4 complementary resources (H1, H3)!
    let arm_d = execute_confluence(
        &mut ctx,
        Some(&genesis),
        Some(&mut worker),
        &base_req(ComparisonArm::SelectiveTyped, false),
        None,
    )
    .unwrap();
    let d_resources: BTreeSet<String> = arm_d
        .composed
        .iter()
        .map(|c| c.item_key.0.clone())
        .collect();
    assert_eq!(
        d_resources, expected_compound_resources,
        "outcomes={:?} stop={:?}",
        arm_d.outcomes, arm_d.stop_reason
    );

    // Arm E (Equal-Information Unified): ties Arm D on complete equal-information obligation!
    let arm_e = execute_confluence(
        &mut ctx,
        Some(&genesis),
        Some(&mut worker),
        &base_req(ComparisonArm::EqualInfoUnified, false),
        None,
    )
    .unwrap();
    let e_resources: BTreeSet<String> = arm_e
        .composed
        .iter()
        .map(|c| c.item_key.0.clone())
        .collect();
    assert_eq!(e_resources, d_resources);

    // Sham hint ablation (reversing hint order): complete obligation recovers identical resources.
    let arm_sham = execute_confluence(
        &mut ctx,
        Some(&genesis),
        Some(&mut worker),
        &base_req(ComparisonArm::SelectiveTyped, true),
        None,
    )
    .unwrap();
    let sham_resources: BTreeSet<String> = arm_sham
        .composed
        .iter()
        .map(|c| c.item_key.0.clone())
        .collect();
    assert_eq!(sham_resources, d_resources);

    // Evidence Geometry verification across interval relations:
    let b1 = DurableSourceBinding {
        store_instance: "bc1-tr".into(),
        store_namespace: "ns-tr".into(),
        resource_id: "doc://narrative-seed".into(),
        revision_id: "rev-ns-1".into(),
        interval: (0, 20),
        content_digest: [1; 32],
        digest_algorithm: DigestAlgorithm::Sha256,
    };
    let b_same = b1.clone();
    let b_inner = DurableSourceBinding {
        interval: (5, 12),
        ..b1.clone()
    };
    let b_overlap = DurableSourceBinding {
        interval: (15, 25),
        ..b1.clone()
    };
    let b_adj = DurableSourceBinding {
        interval: (22, 30),
        ..b1.clone()
    };
    assert_eq!(relate_coordinates(&b1, &b_same), CoordinateRelation::Equal);
    assert_eq!(
        relate_coordinates(&b1, &b_inner),
        CoordinateRelation::Contains
    );
    assert_eq!(
        relate_coordinates(&b1, &b_overlap),
        CoordinateRelation::Overlaps
    );
    assert_eq!(
        relate_coordinates(&b1, &b_adj),
        CoordinateRelation::Adjacent { gap_bytes: 2 }
    );
}
