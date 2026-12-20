//! PH-06 Integrity Territory Verification:
//! 1. Live GENESIS / Universe pin drift & missing pin refusal under strict_organ_pins
//! 2. Live Memory Ascent Graph topology & authority hash drift refusal
//! 3. Live First Breath space / generation / representation / historical activation refusal
//! 4. Final read-set revalidation & mid-execution permission revocation (BeforeReturn)

use dragonfly_alex::ScopeKey;
use memory_ascent_bc1::{Database as Bc102Database, RevisionRef as Bc102RevisionRef};
use memory_ascent_bc1_03::{
    ChangeSet, Database as Bc103Database, RelationInput, RelationKind, ResourceMutation,
    RevisionInput, RevisionRef,
};
use memory_ascent_graph::{LexicalLayer, Universe};
use pharos_confluence::{
    execute_confluence, ComparisonArm, ConfluenceContext, ConfluenceEnvironment, ConfluenceRequest,
    NumericalOccurrenceSpec, NumericalSpaceSpec, NumericalWorkerSession, ObligationKind, OrganId,
    SchedulerBudget, MAX_WIRE_FRAME_BYTES,
};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::source_provider::PermissionCheckStage;
use pharos_lexicon::{
    AuthorityEntry, AuthorityInstance, AuthorizedSourcePopulation, Bc1SourceProvider, Change,
    ConservationError, IdentityRef, LexicalProfile, Lifecycle, PermissiveSourceAccess,
    PharosLexicon, PopulationMode, ReadPolicy, ReverseInterpretation, SourceAccessContext,
};
use std::collections::{BTreeMap, BTreeSet};
use std::sync::atomic::{AtomicUsize, Ordering};
use tempfile::tempdir;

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

struct MidRunRevokingAccess {
    target_revoked_late: String,
    seen_before_return: AtomicUsize,
    digest: [u8; 32],
}

impl MidRunRevokingAccess {
    fn new(target_revoked_late: &str) -> Self {
        let mut digest = [0u8; 32];
        for (i, b) in target_revoked_late.as_bytes().iter().enumerate() {
            digest[i % 32] ^= *b;
        }
        Self {
            target_revoked_late: target_revoked_late.to_owned(),
            seen_before_return: AtomicUsize::new(0),
            digest,
        }
    }
}

impl SourceAccessContext for MidRunRevokingAccess {
    fn authorize_source(
        &self,
        _store_namespace: &str,
        resource_id: &str,
        stage: PermissionCheckStage,
    ) -> std::result::Result<(), String> {
        if resource_id == self.target_revoked_late && stage == PermissionCheckStage::BeforeReturn {
            // Allow initial circuit-level checks; deny once reached in final read-set revalidation.
            if self.seen_before_return.fetch_add(1, Ordering::SeqCst) >= 3 {
                return Err("revoked before final return".into());
            }
        }
        Ok(())
    }

    fn context_digest(&self) -> [u8; 32] {
        self.digest
    }

    fn allow_identity(&self, _id: &IdentityRef) -> bool {
        true
    }
}

#[test]
fn integrity_cross_organ_live_pins_and_final_read_set_revalidation() {
    let _ = MAX_WIRE_FRAME_BYTES;
    let dir = tempdir().unwrap();
    let db_path = dir.path().join("ph06_integrity.sqlite");
    let scratch = dir.path().join("scratch");
    std::fs::create_dir_all(&scratch).unwrap();

    let docs = [
        (
            "doc://seed",
            "rev-1",
            "Lighthouse beacon primary signal active.",
        ),
        (
            "doc://hop",
            "rev-2",
            "Secondary relay annex dependency note.",
        ),
        (
            "doc://num",
            "rev-3",
            "Subsurface telemetry drift observation.",
        ),
    ];
    let mut bc103 = Bc103Database::open(&db_path).unwrap();
    bc103
        .apply_change(&ChangeSet {
            commit_id: "c1".into(),
            idempotency_key: "ik1".into(),
            resources: docs
                .iter()
                .map(|(r, v, txt)| ResourceMutation {
                    resource_id: (*r).into(),
                    expected_current: None,
                    revision: RevisionInput {
                        revision_id: (*v).into(),
                        format_id: "text/utf-8".into(),
                        schema_id: "ph06/int/v1".into(),
                        payload: txt.as_bytes().to_vec(),
                    },
                })
                .collect(),
            relations: vec![RelationInput {
                relation_id: "r1".into(),
                kind: RelationKind::DependsOn,
                from: RevisionRef::new("doc://seed", "rev-1"),
                to: RevisionRef::new("doc://hop", "rev-2"),
            }],
        })
        .unwrap();

    let mut worker = NumericalWorkerSession::open(&db_path).unwrap();
    let space = NumericalSpaceSpec {
        producer_id: "ph06-enc".into(),
        configuration_sha256: "f".repeat(64),
        dimension: 16,
        metric: "inner_product_f32".into(),
        normalization: "unit_l2".into(),
        role: "symmetric".into(),
    };
    let b1 = worker
        .build_and_publish(
            "g1",
            &space,
            4,
            true,
            &[NumericalOccurrenceSpec {
                occurrence_id: "occ-num".into(),
                kind: "sensor".into(),
                resource_id: "doc://num".into(),
                revision_id: "rev-3".into(),
                start: 0,
                end: docs[2].2.len() as u64,
            }],
            &unit_vec(16, &[(0, 1.0)]),
            &scratch,
        )
        .unwrap();
    worker
        .activate(
            &b1.generation_resource_id,
            &b1.generation_revision_id,
            true,
            true,
        )
        .unwrap();

    let bc102 = Bc102Database::open(&db_path).unwrap();
    let bc102_revs: Vec<Bc102RevisionRef> = docs
        .iter()
        .map(|(r, v, _)| Bc102RevisionRef::new(*r, *v))
        .collect();
    let universe = Universe::build(&bc102, &bc102_revs).unwrap();
    let genesis = LexicalLayer::build(&universe).unwrap();

    let inst = AuthorityInstance::new("ph06-int", "pharos.ph06/v1").unwrap();
    let mut auth = FixtureAuthority::with_explicit_withdrawals(inst.clone());
    auth.commit(vec![Change::Upsert(AuthorityEntry {
        local_id: 1,
        label: "Lighthouse beacon".into(),
        aliases: vec![],
        kind: None,
        scope: ScopeKey::default(),
        lifecycle: Lifecycle::Live,
    })]);
    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&auth).unwrap();
    let gen = lex.build_generation().unwrap();

    let provider = Bc1SourceProvider::new(&bc103, "bc1-int", "ns-int");
    let pop = AuthorizedSourcePopulation::new(
        "bc1-int",
        "ns-int",
        docs.iter().map(|(r, _, _)| (*r).to_owned()).collect(),
    );
    let access = PermissiveSourceAccess;

    // 1. Valid strict live-pinned run passes & records every organ pin + final read-set check!
    let strict_env = ConfluenceEnvironment::pin(
        &provider,
        &pop,
        &lex,
        &gen,
        &[&auth],
        &access,
        ReadPolicy::RequireCurrent,
        Some("ma-graph-exercise-v01".into()),
        None,
        None,
        Some((
            b1.space_id.clone(),
            b1.generation_id.clone(),
            b1.representation_id.clone(),
        )),
    )
    .unwrap()
    .with_live_organ_pins(&bc102, &universe, &BTreeSet::new(), &BTreeMap::new())
    .unwrap();

    let base_req = ConfluenceRequest {
        arm: ComparisonArm::SelectiveTyped,
        obligations: vec![
            ObligationKind::DirectLexical,
            ObligationKind::IdentityConditionedSources,
            ObligationKind::RegisteredGraphTraversal,
            ObligationKind::NumericalNeighbor,
            ObligationKind::CompoundComposition,
        ],
        direct_revision: None,
        lexical_query: Some("primary".into()),
        target_identities: BTreeSet::from([IdentityRef::of(&inst, 1)]),
        alias_expansion_terms: vec![],
        reverse_interpretation: ReverseInterpretation::ObservedIdentity,
        population_mode: PopulationMode::SelectedPopulation,
        three_eyes_policy: None,
        allow_registered_graph_identity: false,
        graph_identity_overlay: BTreeMap::new(),
        denied_resources: BTreeSet::new(),
        numerical_space_id: Some(b1.space_id.clone()),
        numerical_query: Some(unit_vec(16, &[(0, 1.0)])),
        scope: ScopeKey::default(),
        budget: SchedulerBudget::default(),
        sham_shuffle_hints: false,
    };

    let mut ctx_ok = ConfluenceContext::new(
        &strict_env,
        &lex,
        &gen,
        &provider,
        &bc102,
        &universe,
        &[&auth],
        &access,
        8,
        512 * 1024,
    );
    let ok_rep = execute_confluence(
        &mut ctx_ok,
        Some(&genesis),
        Some(&mut worker),
        &base_req,
        None,
    )
    .unwrap();
    assert_eq!(ok_rep.composed.len(), 3);
    assert!(ok_rep.integrity_ledger.genesis_pin_checks >= 1);
    assert!(ok_rep.integrity_ledger.graph_pin_checks >= 1);
    assert!(ok_rep.integrity_ledger.numerical_pin_checks >= 2);
    assert!(ok_rep.integrity_ledger.final_read_set_checks >= 3);

    // 2. Drifted GENESIS / Universe pin refuses!
    let mut bad_gen_env = strict_env.clone();
    bad_gen_env.genesis_universe_digest = Some([0xAB; 32]);
    let mut ctx_bad_gen = ConfluenceContext::new(
        &bad_gen_env,
        &lex,
        &gen,
        &provider,
        &bc102,
        &universe,
        &[&auth],
        &access,
        0,
        0,
    );
    let err_gen =
        execute_confluence(&mut ctx_bad_gen, Some(&genesis), None, &base_req, None).unwrap_err();
    assert!(err_gen.to_string().contains("stale GENESIS universe"));

    // 3. Drifted Graph topology pin refuses cleanly!
    let mut bad_graph_env = strict_env.clone();
    bad_graph_env.graph_topology_digest = Some([0xCD; 32]);
    let mut ctx_bad_graph = ConfluenceContext::new(
        &bad_graph_env,
        &lex,
        &gen,
        &provider,
        &bc102,
        &universe,
        &[&auth],
        &access,
        0,
        0,
    );
    let err_graph = execute_confluence(
        &mut ctx_bad_graph,
        Some(&genesis),
        None,
        &ConfluenceRequest {
            obligations: vec![
                ObligationKind::DirectLexical,
                ObligationKind::RegisteredGraphTraversal,
            ],
            target_identities: BTreeSet::new(),
            numerical_space_id: None,
            numerical_query: None,
            ..base_req.clone()
        },
        None,
    )
    .unwrap_err();
    assert!(err_graph
        .to_string()
        .contains("stale MemoryAscentGraph pin"));

    // 4. First Breath worker switched to a DIFFERENT generation (g2 != pinned g1) -> pre-acquire describe check refuses!
    let b2 = worker
        .build_and_publish(
            "g2",
            &space,
            4,
            true,
            &[NumericalOccurrenceSpec {
                occurrence_id: "occ-seed".into(),
                kind: "text".into(),
                resource_id: "doc://seed".into(),
                revision_id: "rev-1".into(),
                start: 0,
                end: docs[0].2.len() as u64,
            }],
            &unit_vec(16, &[(0, 0.9), (1, 0.4)]),
            &scratch,
        )
        .unwrap();
    worker
        .activate(
            &b2.generation_resource_id,
            &b2.generation_revision_id,
            true,
            true,
        )
        .unwrap();
    let rep_drift_num = execute_confluence(
        &mut ctx_ok,
        Some(&genesis),
        Some(&mut worker),
        &base_req,
        None,
    )
    .unwrap();
    assert!(format!(
        "{:?}",
        rep_drift_num.outcomes.get(&OrganId::FirstBreathNumerical)
    )
    .contains("stale numerical generation pin"));
    // Worker holding historical activation (b1 under AllowHistorical) -> refused under RequireCurrent!
    worker
        .activate(
            &b1.generation_resource_id,
            &b1.generation_revision_id,
            true,
            false,
        )
        .unwrap();
    let rep_hist = execute_confluence(
        &mut ctx_ok,
        Some(&genesis),
        Some(&mut worker),
        &base_req,
        None,
    )
    .unwrap();
    assert!(format!(
        "{:?}",
        rep_hist.outcomes.get(&OrganId::FirstBreathNumerical)
    )
    .contains("historical activation under RequireCurrent"));
    // Worker left un-activated -> refused under RequireCurrent!
    worker.release().unwrap();
    let rep_unact = execute_confluence(
        &mut ctx_ok,
        Some(&genesis),
        Some(&mut worker),
        &base_req,
        None,
    )
    .unwrap();
    assert!(format!(
        "{:?}",
        rep_unact.outcomes.get(&OrganId::FirstBreathNumerical)
    )
    .contains("no activated generation"));
    worker
        .activate(
            &b2.generation_resource_id,
            &b2.generation_revision_id,
            true,
            true,
        )
        .unwrap();

    // 5. Mid-execution permission revocation before final read-set BeforeReturn check -> returns PermissionDenied!
    let revoking = MidRunRevokingAccess::new("doc://hop");
    let rev_env = ConfluenceEnvironment::pin(
        &provider,
        &pop,
        &lex,
        &gen,
        &[&auth],
        &revoking,
        ReadPolicy::RequireCurrent,
        Some("ma-graph-exercise-v01".into()),
        None,
        None,
        Some((
            b2.space_id.clone(),
            b2.generation_id.clone(),
            b2.representation_id.clone(),
        )),
    )
    .unwrap()
    .with_live_organ_pins(&bc102, &universe, &BTreeSet::new(), &BTreeMap::new())
    .unwrap();
    let mut ctx_rev = ConfluenceContext::new(
        &rev_env,
        &lex,
        &gen,
        &provider,
        &bc102,
        &universe,
        &[&auth],
        &revoking,
        0,
        0,
    );
    let err_mid = execute_confluence(
        &mut ctx_rev,
        Some(&genesis),
        Some(&mut worker),
        &base_req,
        None,
    )
    .unwrap_err();
    assert!(
        matches!(
            err_mid,
            ConservationError::PermissionDenied {
                stage: PermissionCheckStage::BeforeReturn,
                ..
            }
        ),
        "got err_mid={err_mid:?}"
    );
}
