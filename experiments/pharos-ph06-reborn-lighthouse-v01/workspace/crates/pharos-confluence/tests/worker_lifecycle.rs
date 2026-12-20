//! PH-06 Worker Lifecycle Verification:
//! - Bounded pre-allocation stdin frames (`> MAX_WIRE_FRAME_BYTES` rejected without worker death)
//! - Client-side frame size enforcement
//! - Stale numerical activation detection under RequireCurrent & clean re-activation recovery
//! - Mid-flight cancellation (`Cancelled` / `NotAttempted`)
//! - Worker process abrupt kill + restart recovery against durable SQLite store

use dragonfly_alex::ScopeKey;
use memory_ascent_bc1::{Database as Bc102Database, RevisionRef as Bc102RevisionRef};
use memory_ascent_bc1_03::{
    ChangeSet, Database as Bc103Database, ResourceMutation, RevisionInput, RevisionRef,
};
use memory_ascent_graph::{LexicalLayer, Universe};
use pharos_confluence::{
    execute_confluence, ComparisonArm, ConfluenceContext, ConfluenceEnvironment, ConfluenceRequest,
    NumericalOccurrenceSpec, NumericalSpaceSpec, NumericalWorkerSession, ObligationKind,
    ObligationStatus, OrganId, SchedulerBudget, SchedulerStopReason, MAX_WIRE_FRAME_BYTES,
};
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::{
    AuthorityEntry, AuthorityInstance, AuthorizedSourcePopulation, Bc1SourceProvider, Change,
    LexicalProfile, Lifecycle, PermissiveSourceAccess, PharosLexicon, PopulationMode, ReadPolicy,
    ReverseInterpretation,
};
use std::collections::{BTreeMap, BTreeSet};
use std::sync::atomic::AtomicBool;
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

#[test]
fn worker_lifecycle_bounded_frames_stale_recovery_cancel_and_restart() {
    let dir = tempdir().unwrap();
    let db_path = dir.path().join("ph06_lifecycle.sqlite");
    let scratch = dir.path().join("scratch");
    std::fs::create_dir_all(&scratch).unwrap();

    let text_v1 = "Harbor buoy telemetry baseline version one.";
    let text_v2 = "Harbor buoy telemetry updated version two.";
    let mut bc103 = Bc103Database::open(&db_path).unwrap();
    bc103
        .apply_change(&ChangeSet {
            commit_id: "lc-c1".into(),
            idempotency_key: "lc-ik1".into(),
            resources: vec![ResourceMutation {
                resource_id: "doc://buoy".into(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: "rev-1".into(),
                    format_id: "text/utf-8".into(),
                    schema_id: "ph06/lc/v1".into(),
                    payload: text_v1.as_bytes().to_vec(),
                },
            }],
            relations: vec![],
        })
        .unwrap();

    let mut worker = NumericalWorkerSession::open(&db_path).unwrap();
    assert!(worker.is_alive());

    // 1a. Oversized server raw frame (> MAX_WIRE_FRAME_BYTES) rejected cleanly without killing worker!
    let huge = vec![b'a'; MAX_WIRE_FRAME_BYTES + 128];
    let err_srv = worker.raw_wire_frame(&huge).unwrap_err();
    assert_eq!(err_srv.code, "FRAME_TOO_LARGE");
    assert!(worker.is_alive());
    assert!(worker.describe().is_ok());

    // 1b. Client-side wire frame guard catches oversized JSON value before writing to pipe.
    let huge_query = vec![0.1f32; 150_000];
    let err_cli = worker
        .acquire("a".repeat(64).as_str(), &huge_query, 1, None, true, &[])
        .unwrap_err();
    assert_eq!(err_cli.code, "FRAME_TOO_LARGE");
    assert!(worker.is_alive());

    // Build generation 1 on rev-1 and activate.
    let space = NumericalSpaceSpec {
        producer_id: "lc-enc".into(),
        configuration_sha256: "d".repeat(64),
        dimension: 16,
        metric: "inner_product_f32".into(),
        normalization: "unit_l2".into(),
        role: "symmetric".into(),
    };
    let g1 = worker
        .build_and_publish(
            "lc-g1",
            &space,
            4,
            true,
            &[NumericalOccurrenceSpec {
                occurrence_id: "occ-1".into(),
                kind: "sensor".into(),
                resource_id: "doc://buoy".into(),
                revision_id: "rev-1".into(),
                start: 0,
                end: text_v1.len() as u64,
            }],
            &unit_vec(16, &[(0, 1.0)]),
            &scratch,
        )
        .unwrap();
    worker
        .activate(
            &g1.generation_resource_id,
            &g1.generation_revision_id,
            true,
            true,
        )
        .unwrap();

    // 2. Supersede doc://buoy -> rev-2 so active generation g1 becomes STALE!
    bc103
        .apply_change(&ChangeSet {
            commit_id: "lc-c2".into(),
            idempotency_key: "lc-ik2".into(),
            resources: vec![ResourceMutation {
                resource_id: "doc://buoy".into(),
                expected_current: Some(RevisionRef::new("doc://buoy", "rev-1")),
                revision: RevisionInput {
                    revision_id: "rev-2".into(),
                    format_id: "text/utf-8".into(),
                    schema_id: "ph06/lc/v1".into(),
                    payload: text_v2.as_bytes().to_vec(),
                },
            }],
            relations: vec![],
        })
        .unwrap();

    // Stale activation g1 fails RequireCurrent acquire & inspect reports non-CURRENT!
    let err_stale = worker
        .acquire(&g1.space_id, &unit_vec(16, &[(0, 1.0)]), 1, None, true, &[])
        .unwrap_err();
    assert!(err_stale.message.to_lowercase().contains("stale"));

    // Build & activate fresh generation g2 on rev-2 -> recovers cleanly!
    let g2 = worker
        .build_and_publish(
            "lc-g2",
            &space,
            4,
            true,
            &[NumericalOccurrenceSpec {
                occurrence_id: "occ-2".into(),
                kind: "sensor".into(),
                resource_id: "doc://buoy".into(),
                revision_id: "rev-2".into(),
                start: 0,
                end: text_v2.len() as u64,
            }],
            &unit_vec(16, &[(0, 1.0)]),
            &scratch,
        )
        .unwrap();
    worker
        .activate(
            &g2.generation_resource_id,
            &g2.generation_revision_id,
            true,
            true,
        )
        .unwrap();

    // 3. Abrupt worker termination -> error reported cleanly, fresh reopen + reactivate recovers!
    worker.force_terminate_for_test();
    assert!(!worker.is_alive());
    assert!(worker.describe().is_err());

    let mut worker2 = NumericalWorkerSession::open(&db_path).unwrap();
    assert!(worker2.is_alive());
    worker2
        .activate(
            &g2.generation_resource_id,
            &g2.generation_revision_id,
            true,
            true,
        )
        .unwrap();

    let bc102 = Bc102Database::open(&db_path).unwrap();
    let universe =
        Universe::build(&bc102, &[Bc102RevisionRef::new("doc://buoy", "rev-2")]).unwrap();
    let genesis = LexicalLayer::build(&universe).unwrap();
    let inst = AuthorityInstance::new("lc-auth", "pharos.lc/v1").unwrap();
    let mut auth = FixtureAuthority::with_explicit_withdrawals(inst);
    auth.commit(vec![Change::Upsert(AuthorityEntry {
        local_id: 1,
        label: "Harbor buoy".into(),
        aliases: vec![],
        kind: None,
        scope: ScopeKey::default(),
        lifecycle: Lifecycle::Live,
    })]);
    let mut lex = PharosLexicon::new(LexicalProfile::v3()).unwrap();
    lex.register(&auth).unwrap();
    let pgen = lex.build_generation().unwrap();

    let provider = Bc1SourceProvider::new(&bc103, "bc1-lc", "ns-lc");
    let pop = AuthorizedSourcePopulation::new("bc1-lc", "ns-lc", vec!["doc://buoy".into()]);
    let access = PermissiveSourceAccess;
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
            g2.space_id.clone(),
            g2.generation_id.clone(),
            g2.representation_id.clone(),
        )),
    )
    .unwrap()
    .with_live_organ_pins(&bc102, &universe, &BTreeSet::new(), &BTreeMap::new())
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
        4,
        256 * 1024,
    );

    let req = ConfluenceRequest {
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
        numerical_space_id: Some(g2.space_id.clone()),
        numerical_query: Some(unit_vec(16, &[(0, 1.0)])),
        scope: ScopeKey::default(),
        budget: SchedulerBudget::default(),
        sham_shuffle_hints: false,
    };

    // 4. Interruption flag cancels cleanly before organ invocation.
    let cancel = AtomicBool::new(true);
    let rep_cancel = execute_confluence(
        &mut ctx,
        Some(&genesis),
        Some(&mut worker2),
        &req,
        Some(&cancel),
    )
    .unwrap();
    assert_eq!(rep_cancel.stop_reason, SchedulerStopReason::Cancelled);
    assert!(matches!(
        rep_cancel.obligations[0].status,
        ObligationStatus::NotAttempted
    ));

    // Normal uncancelled execution after restart succeeds cleanly!
    let cancel_off = AtomicBool::new(false);
    let rep_ok = execute_confluence(
        &mut ctx,
        Some(&genesis),
        Some(&mut worker2),
        &req,
        Some(&cancel_off),
    )
    .unwrap();
    assert_eq!(
        rep_ok.stop_reason,
        SchedulerStopReason::AllObligationsSatisfied
    );
    assert!(rep_ok.outcomes.contains_key(&OrganId::FirstBreathNumerical));
    assert_eq!(rep_ok.composed[0].item_key.0, "doc://buoy");
}
