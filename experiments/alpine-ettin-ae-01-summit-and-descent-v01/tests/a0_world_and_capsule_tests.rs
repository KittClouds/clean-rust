use alpine_ettin_ae01::capsule::{
    hex_encode, serialize_capsule, verify_and_extract_sections, AuthoritySection, CapsuleError,
    CapsuleHeaderMeta, FIXED_HEADER_LEN, REQUIRED_GENERATION_AUTHORITY, TRAILER_LEN,
    VERIFICATION_SCOPE_RESEARCH_HOLD,
};
use alpine_ettin_ae01::exact_s0::{
    denotation_hash, AcquireOutcome, ExactProgramEnumerator, ExactS0Machine, L0VersionSpace,
    S0Config, SupportStatus, CAPSULE_SCHEMA_ID,
};
use alpine_ettin_ae01::generator::{
    CONFIRM_VERBS, DEV_VERBS, SELECT_VERBS, STRESS_VERBS, TRAIN_VERBS,
};
use alpine_ettin_ae01::lang::{parse_prompt, render_ast, TemplateFamily};
use alpine_ettin_ae01::world::{
    apply_prim_op, apply_prim_ops_atomic, eval_relational_obs, eval_relational_query,
    execute_ast_with_mapping, obs_to_i8, states_to_bytes, ActionCall, Clause, Condition,
    ContainerMeta, FormalOp, InstructionAst, ObsVal, PrimKind, PrimOp, QueryItem, QueryKind,
    SourceAuthority, StateVal, SupportEvent, TargetRelation, TriState, VerbProgram, WorldError,
};
use hmac::{Hmac, Mac};
use sha2::{Digest, Sha256};
use std::collections::{HashMap, HashSet};

fn sample_containers() -> Vec<ContainerMeta> {
    vec![
        ContainerMeta {
            handle: 0,
            surface: "Mara".into(),
            role_tag: "primary".into(),
        },
        ContainerMeta {
            handle: 1,
            surface: "Elara".into(),
            role_tag: "primary".into(),
        },
        ContainerMeta {
            handle: 2,
            surface: "Vorn".into(),
            role_tag: "primary".into(),
        },
        ContainerMeta {
            handle: 3,
            surface: "Kestrel".into(),
            role_tag: "primary".into(),
        },
    ]
}

fn colliding_containers() -> Vec<ContainerMeta> {
    vec![
        ContainerMeta {
            handle: 0,
            surface: "Oak".into(),
            role_tag: "upper".into(),
        },
        ContainerMeta {
            handle: 1,
            surface: "Oak".into(),
            role_tag: "spare".into(),
        },
        ContainerMeta {
            handle: 2,
            surface: "Pine".into(),
            role_tag: "primary".into(),
        },
        ContainerMeta {
            handle: 3,
            surface: "Oak".into(),
            role_tag: "main".into(),
        },
    ]
}

#[test]
fn primop_semantics_and_atomic_rollback() {
    let init = vec![
        StateVal::Alpha,
        StateVal::Beta,
        StateVal::Gamma,
        StateVal::Empty,
    ];
    let mut s = init.clone();
    // Valid atomic transaction: Copy(0, 3); Swap(1, 2)
    apply_prim_ops_atomic(&mut s, &[PrimOp::Copy(0, 3), PrimOp::Swap(1, 2)]).unwrap();
    assert_eq!(
        s,
        vec![StateVal::Alpha, StateVal::Gamma, StateVal::Beta, StateVal::Alpha]
    );

    // Invalid transaction: first op is valid Clear(0), second op is invalid Move(1, 1) -> ZERO partial side effects!
    let before = s.clone();
    let err = apply_prim_ops_atomic(&mut s, &[PrimOp::Clear(0), PrimOp::Move(1, 1)]).unwrap_err();
    assert!(matches!(err, WorldError::InvalidOperand { .. }));
    assert_eq!(s, before);

    // Out-of-range operand
    let err2 = apply_prim_op(&mut s, PrimOp::Swap(0, 9)).unwrap_err();
    assert!(matches!(err2, WorldError::InvalidOperand { .. }));
    assert_eq!(s, before);
}

#[test]
fn l0_version_space_24bit_and_noisy_bayesian() {
    let verbs = vec![
        "velk".into(),
        "nuf".into(),
        "zorp".into(),
        "dax".into(),
    ];
    let containers = sample_containers();

    // NoSupport => 24/24 uniform
    let mut vs = L0VersionSpace::new(verbs.clone(), 0.0);
    assert_eq!(vs.consistent_count(), 24);
    assert_eq!(vs.status(), SupportStatus::NoSupport);
    let post = vs.posterior();
    assert!((post[0] - 1.0 / 24.0).abs() < 1e-12);

    // Observe velk(0,1) = Copy, zorp(0,1) = Swap, dax(0,1) = Move => uniquely identifies all 4!
    let obs_init = vec![ObsVal::Alpha, ObsVal::Beta, ObsVal::Gamma, ObsVal::Delta];
    let ast_velk = parse_prompt("Velk Mara into Elara.", &containers, &verbs)
        .unwrap()
        .ast_candidates;
    vs.update_lawful(
        &ast_velk,
        &obs_init,
        &[ObsVal::Alpha, ObsVal::Alpha, ObsVal::Gamma, ObsVal::Delta],
    )
    .unwrap();
    assert_eq!(vs.status(), SupportStatus::PartialSupport);
    assert!(vs.consistent_count() > 1 && vs.consistent_count() < 24);

    let ast_zorp = parse_prompt("Zorp Mara and Elara.", &containers, &verbs)
        .unwrap()
        .ast_candidates;
    vs.update_lawful(
        &ast_zorp,
        &obs_init,
        &[ObsVal::Beta, ObsVal::Alpha, ObsVal::Gamma, ObsVal::Delta],
    )
    .unwrap();

    let ast_dax = parse_prompt("Dax Mara into Elara.", &containers, &verbs)
        .unwrap()
        .ast_candidates;
    vs.update_lawful(
        &ast_dax,
        &obs_init,
        &[ObsVal::Empty, ObsVal::Alpha, ObsVal::Gamma, ObsVal::Delta],
    )
    .unwrap();

    assert_eq!(vs.consistent_count(), 1);
    assert_eq!(vs.status(), SupportStatus::Identifiable);

    // Conflicting support empties the 24-bit mask!
    vs.update_lawful(
        &ast_dax,
        &obs_init,
        &[ObsVal::Beta, ObsVal::Alpha, ObsVal::Gamma, ObsVal::Delta],
    )
    .unwrap();
    assert_eq!(vs.consistent_count(), 0);
    assert_eq!(vs.status(), SupportStatus::ConflictingSupport);

    // Bayesian noisy recovery under eps_noise = 0.10 despite 1 corrupted slot!
    let mut noisy_vs = L0VersionSpace::new(verbs.clone(), 0.10);
    for _ in 0..3 {
        noisy_vs
            .update_noisy(
                &ast_velk,
                &obs_init,
                &[ObsVal::Alpha, ObsVal::Alpha, ObsVal::Gamma, ObsVal::Delta],
            )
            .unwrap();
        noisy_vs
            .update_noisy(
                &ast_zorp,
                &obs_init,
                &[ObsVal::Beta, ObsVal::Alpha, ObsVal::Gamma, ObsVal::Delta],
            )
            .unwrap();
        noisy_vs
            .update_noisy(
                &ast_dax,
                &obs_init,
                &[ObsVal::Empty, ObsVal::Alpha, ObsVal::Gamma, ObsVal::Delta],
            )
            .unwrap();
    }
    // Inject one noisy flip on slot 2
    noisy_vs
        .update_noisy(
            &ast_velk,
            &obs_init,
            &[ObsVal::Alpha, ObsVal::Alpha, ObsVal::Omega, ObsVal::Delta],
        )
        .unwrap();
    let noisy_post = noisy_vs.posterior();
    let best_idx = noisy_post
        .iter()
        .enumerate()
        .max_by(|a, b| a.1.total_cmp(b.1))
        .unwrap()
        .0;
    assert!(noisy_post[best_idx] > 0.99);
    assert_eq!(noisy_vs.bijection_mapping(best_idx)["velk"], VerbProgram::primitive(PrimKind::Copy));
    assert_eq!(noisy_vs.bijection_mapping(best_idx)["nuf"], VerbProgram::primitive(PrimKind::Clear));
}

#[test]
fn l1_denotation_quotient_and_budget() {
    // FLIPSHIFT(a,b,c) = SWAP(a,b); MOVE(b,c) has exact same denotation as MOVE(a,c); MOVE(b,a)
    let p1 = VerbProgram {
        arity: 3,
        ops: vec![FormalOp::Swap(0, 1), FormalOp::Move(1, 2)],
    };
    let p2 = VerbProgram {
        arity: 3,
        ops: vec![FormalOp::Move(0, 2), FormalOp::Move(1, 0)],
    };
    assert_eq!(denotation_hash(&p1), denotation_hash(&p2));

    // Enumerate arity-3 up to len 4: finds all 64 distinct denotations quickly
    let (classes, summary) = ExactProgramEnumerator::enumerate(3, 4, 50_000);
    assert!(!summary.unresolved_budget_hit);
    assert_eq!(summary.distinct_denotations, 64);
    assert!(classes.iter().any(|c| c.hash == denotation_hash(&p1)));

    // Small search_cap triggers unresolved_budget_hit
    let (_, budget_summary) = ExactProgramEnumerator::enumerate(3, 4, 15);
    assert!(budget_summary.unresolved_budget_hit);
    assert_eq!(budget_summary.candidates_examined, 15);

    // Filter single composite verb from multi-world probes
    let examples = vec![
        (
            vec![ObsVal::Alpha, ObsVal::Beta, ObsVal::Gamma],
            vec![ObsVal::Beta, ObsVal::Empty, ObsVal::Alpha],
            vec![0, 1, 2],
        ),
        (
            vec![ObsVal::Delta, ObsVal::Empty, ObsVal::Sigma],
            vec![ObsVal::Empty, ObsVal::Empty, ObsVal::Delta],
            vec![0, 1, 2],
        ),
    ];
    let (consistent, filt_sum) =
        ExactProgramEnumerator::filter_single_verb("flipshift", 3, 3, 50_000, &examples).unwrap();
    assert_eq!(filt_sum.consistent_hypotheses, 1);
    assert!(!filt_sum.underidentified);
    assert_eq!(denotation_hash(&consistent[0]), denotation_hash(&p1));
}

#[test]
fn l2_before_negation_conditionals_ambiguity_and_partial_obs() {
    let containers = sample_containers();
    let verbs: Vec<String> = vec!["velk".into(), "nuf".into(), "zorp".into(), "dax".into()];
    let mut map = HashMap::new();
    map.insert("velk".into(), VerbProgram::primitive(PrimKind::Copy));
    map.insert("nuf".into(), VerbProgram::primitive(PrimKind::Clear));
    map.insert("zorp".into(), VerbProgram::primitive(PrimKind::Swap));
    map.insert("dax".into(), VerbProgram::primitive(PrimKind::Move));

    // 1. TPL_B Before + passive + unless:
    // "Prior to nuffing Kestrel, let Mara and Elara be zorped unless Elara holds beta."
    let parsed = parse_prompt(
        "Prior to nuffing Kestrel, let Mara and Elara be zorped unless Elara holds beta.",
        &containers,
        &verbs,
    )
    .unwrap();
    assert_eq!(parsed.ast_candidates.len(), 1);
    let ast = &parsed.ast_candidates[0];
    assert_eq!(ast.clauses.len(), 2);
    // Executed order: zorp(Mara, Elara) [unless Elara==beta], then nuf(Kestrel)
    assert_eq!(ast.clauses[0].action.verb, "zorp");
    assert_eq!(ast.clauses[1].action.verb, "nuf");

    // When Elara holds Alpha -> zorped THEN Kestrel nuffed
    let out1 = execute_ast_with_mapping(
        &[StateVal::Gamma, StateVal::Alpha, StateVal::Delta, StateVal::Sigma],
        ast,
        &map,
    )
    .unwrap();
    assert_eq!(
        out1,
        vec![StateVal::Alpha, StateVal::Gamma, StateVal::Delta, StateVal::Empty]
    );
    // When Elara holds Beta -> zorp skipped, Kestrel still nuffed!
    let out2 = execute_ast_with_mapping(
        &[StateVal::Gamma, StateVal::Beta, StateVal::Delta, StateVal::Sigma],
        ast,
        &map,
    )
    .unwrap();
    assert_eq!(
        out2,
        vec![StateVal::Gamma, StateVal::Beta, StateVal::Delta, StateVal::Empty]
    );

    // 2. Negation is strictly NO-OP (never inverse)
    let neg_parsed = parse_prompt(
        "Refrain from velking Mara into Elara.",
        &containers,
        &verbs,
    )
    .unwrap();
    let s_orig = vec![StateVal::Alpha, StateVal::Beta, StateVal::Gamma, StateVal::Delta];
    let s_neg = execute_ast_with_mapping(&s_orig, &neg_parsed.ast_candidates[0], &map).unwrap();
    assert_eq!(s_neg, s_orig);

    // 3. Conditional with otherwise evaluates ONCE (if branch flips condition, else must NOT fire!)
    // "If Mara is empty, dax Elara into Mara; otherwise nuf Vorn."
    let ifelse = parse_prompt(
        "If Mara is empty, dax Elara into Mara; otherwise nuf Vorn.",
        &containers,
        &verbs,
    )
    .unwrap();
    let out_ie = execute_ast_with_mapping(
        &[StateVal::Empty, StateVal::Beta, StateVal::Gamma, StateVal::Delta],
        &ifelse.ast_candidates[0],
        &map,
    )
    .unwrap();
    // Mara was empty => moved Elara->Mara; Vorn MUST remain Gamma (otherwise must NOT run!)
    assert_eq!(
        out_ie,
        vec![StateVal::Beta, StateVal::Empty, StateVal::Gamma, StateVal::Delta]
    );

    // 4. Same-surface collision: Oak(upper=0) vs Oak(spare=1) vs Oak(main=3)
    let col = colliding_containers();
    let disamb = parse_prompt(
        "Ensure Oak's spare vessel is zorped with Oak's main vessel before nuffing Pine's vault.",
        &col,
        &verbs,
    )
    .unwrap();
    assert!(!disamb.is_ambiguous);
    assert_eq!(disamb.ast_candidates[0].clauses[0].action.args, vec![1, 3]);
    assert_eq!(disamb.ast_candidates[0].clauses[1].action.args, vec![2]);

    let amb = parse_prompt("Velk Oak into Pine.", &col, &verbs).unwrap();
    assert!(amb.is_ambiguous);
    assert_eq!(amb.ast_candidates.len(), 3); // Oak matches handles 0, 1, 3

    // 5. Partial obs: Unknown (-1) stays distinct from Empty (0)
    let partial = [ObsVal::Unknown, ObsVal::Alpha, ObsVal::Empty, ObsVal::Beta];
    assert_eq!(eval_relational_obs(&partial, 0, 0).unwrap(), TriState::Unknown);
    assert_eq!(eval_relational_obs(&partial, 2, 0).unwrap(), TriState::Entailed);
    assert_eq!(
        eval_relational_query(
            &[
                vec![StateVal::Empty, StateVal::Alpha],
                vec![StateVal::Empty, StateVal::Beta]
            ],
            0,
            0
        )
        .unwrap(),
        TriState::Entailed
    );
    assert_eq!(
        eval_relational_query(
            &[
                vec![StateVal::Empty, StateVal::Alpha],
                vec![StateVal::Empty, StateVal::Beta]
            ],
            1,
            1
        )
        .unwrap(),
        TriState::Unknown
    );
}

#[test]
fn exact_s0_lifecycle_capsule_replay_and_conflict() {
    let containers = sample_containers();
    let verbs: Vec<String> = vec!["velk".into(), "nuf".into(), "zorp".into(), "dax".into()];
    let mut map = HashMap::new();
    map.insert("velk".into(), VerbProgram::primitive(PrimKind::Copy));
    map.insert("nuf".into(), VerbProgram::primitive(PrimKind::Clear));
    map.insert("zorp".into(), VerbProgram::primitive(PrimKind::Swap));
    map.insert("dax".into(), VerbProgram::primitive(PrimKind::Move));

    let init = vec![StateVal::Alpha, StateVal::Beta, StateVal::Gamma, StateVal::Delta];
    let make_ev = |idx: usize, verb: &str, args: Vec<u8>, delay: u8| -> SupportEvent {
        let ast = InstructionAst {
            clauses: vec![Clause {
                condition: Condition::Always,
                action: ActionCall {
                    verb: verb.into(),
                    args,
                    negated: false,
                },
                otherwise: None,
            }],
        };
        let ren = render_ast(&ast, &containers, &verbs, TemplateFamily::TplA, None, idx).unwrap();
        let fin = execute_ast_with_mapping(&init, &ast, &map).unwrap();
        let init_i8 = obs_to_i8(&init.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>());
        let fin_i8 = obs_to_i8(&fin.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>());
        SupportEvent {
            event_id: format!("ep1:ev{idx}:v1"),
            seq_idx: idx,
            source_authority: SourceAuthority::LawfulObserved,
            prompt_text: ren.prompt_text,
            initial_obs: init_i8,
            final_obs: if delay == 0 { Some(fin_i8) } else { None },
            feedback_delay: delay,
            parsed_hint_d1_spans: ren.d1_spans,
            parsed_hint_d2_handles: ren.d2_handles,
            parsed_hint_d3_ast: ren.d3_ast,
        }
    };

    let ev0 = make_ev(0, "velk", vec![0, 1], 0);
    let ev1 = make_ev(1, "zorp", vec![0, 1], 0);
    let ev2_delayed = make_ev(2, "dax", vec![0, 1], 2);

    let mut m1 = ExactS0Machine::instantiate(S0Config::default());
    m1.observe(containers.clone(), verbs.clone());
    assert_eq!(m1.acquire(&ev0).unwrap(), AcquireOutcome::ConsumedImmediate);
    // Exact replay ignored
    assert_eq!(m1.acquire(&ev0).unwrap(), AcquireOutcome::ReplayIgnored);
    // Modified payload with same event_id triggers ReplayConflict!
    let mut ev0_bad = ev0.clone();
    ev0_bad.final_obs = Some(vec![0, 0, 0, 0]);
    assert_eq!(m1.acquire(&ev0_bad).unwrap(), AcquireOutcome::ReplayConflict);

    assert_eq!(m1.acquire(&ev1).unwrap(), AcquireOutcome::ConsumedImmediate);
    assert_eq!(
        m1.acquire(&ev2_delayed).unwrap(),
        AcquireOutcome::QueuedPendingFeedback
    );

    // Fork & extract capsule
    let forked = m1.fork();
    let hmac_key = [0x42u8; 32];
    let cap_bytes = forked
        .extract_capsule(&hmac_key, "ae01_s0", "gen0", "manifest_test")
        .unwrap();

    // Cold restore into fresh machine & resume acquisition with delayed feedback
    let mut m2 = ExactS0Machine::instantiate(S0Config::default());
    m2.restore_capsule(&cap_bytes, &hmac_key, "gen0").unwrap();
    let insp = m2.inspect_state();
    assert_eq!(insp.pending_feedback_len, 1);
    assert_eq!(insp.replay_ignored_count, 1);
    assert_eq!(insp.replay_conflict_count, 1);

    // Replaying ev0 post-restore is STILL detected via restored event_consumption_ledger!
    assert_eq!(m2.resume_acquisition(&ev0).unwrap(), AcquireOutcome::ReplayIgnored);

    // Deliver delayed feedback for ev2
    let ast2 = InstructionAst {
        clauses: vec![Clause {
            condition: Condition::Always,
            action: ActionCall {
                verb: "dax".into(),
                args: vec![0, 1],
                negated: false,
            },
            otherwise: None,
        }],
    };
    let fin2 = execute_ast_with_mapping(&init, &ast2, &map).unwrap();
    m2.deliver_feedback(
        &ev2_delayed.event_id,
        obs_to_i8(&fin2.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>()),
    )
    .unwrap();
    assert_eq!(m2.inspect_state().support_status, SupportStatus::Identifiable);

    let q_ast = InstructionAst {
        clauses: vec![Clause {
            condition: Condition::Always,
            action: ActionCall {
                verb: "nuf".into(),
                args: vec![2],
                negated: false,
            },
            otherwise: None,
        }],
    };
    let q_ren = render_ast(&q_ast, &containers, &verbs, TemplateFamily::TplB, None, 0).unwrap();
    let query = QueryItem {
        query_id: "q1".into(),
        query_kind: QueryKind::Relational,
        prompt_text: q_ren.prompt_text,
        initial_obs: obs_to_i8(&init.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>()),
        target_relation: Some(TargetRelation { handle: 2, sym: 0 }),
        parsed_hint_d1_spans: q_ren.d1_spans,
        parsed_hint_d2_handles: q_ren.d2_handles,
        parsed_hint_d3_ast: q_ren.d3_ast,
    };
    let pred = m2.execute(&query).unwrap();
    assert!(!pred.abstained);
    assert_eq!(pred.relational_label, Some(TriState::Entailed));
    assert_eq!(
        pred.expected_world_states,
        vec![states_to_bytes(&[
            StateVal::Alpha,
            StateVal::Beta,
            StateVal::Empty,
            StateVal::Delta
        ])]
    );

    m2.reset_episode();
    assert_eq!(m2.inspect_state().consumed_events_len, 0);
}

#[test]
fn capsule_fail_closed_rejections() {
    let hmac_key = [0x99u8; 32];
    let header = CapsuleHeaderMeta {
        capability_id: "s0".into(),
        parent_gen: "gen1".into(),
        schema_id: CAPSULE_SCHEMA_ID.into(),
        exec_op: "exec".into(),
        upd_op: "upd".into(),
        manifest_id: "man1".into(),
        verification_scope: VERIFICATION_SCOPE_RESEARCH_HOLD,
    };
    let exec = serde_json::json!({ "weights": [1.0, 2.5] });
    let dev = serde_json::json!({ "cursor": 3 });
    let auth = AuthoritySection {
        evidence_manifest_identity: "man1".into(),
        permitted_operation_contract: "RESEARCH_ONLY".into(),
        expected_parent_gen: "gen1".into(),
        generation_authority: REQUIRED_GENERATION_AUTHORITY.into(),
        state_only_verified: true,
    };
    let valid = serialize_capsule(&header, &exec, &dev, &auth, &hmac_key).unwrap();
    let verified = verify_and_extract_sections(&valid, &hmac_key, "gen1", CAPSULE_SCHEMA_ID).unwrap();
    assert_eq!(verified.header.parent_gen, "gen1");

    // 1. Tamper byte inside payload => Sha256Mismatch
    let mut tampered = valid.clone();
    tampered[FIXED_HEADER_LEN + 20] ^= 0x01;
    assert_eq!(
        verify_and_extract_sections(&tampered, &hmac_key, "gen1", CAPSULE_SCHEMA_ID).unwrap_err(),
        CapsuleError::Sha256Mismatch
    );

    // 2. Wrong HMAC key => HmacMismatch
    let wrong_key = [0x11u8; 32];
    assert_eq!(
        verify_and_extract_sections(&valid, &wrong_key, "gen1", CAPSULE_SCHEMA_ID).unwrap_err(),
        CapsuleError::HmacMismatch
    );

    // 3. Truncated => LengthMismatch or TooShort
    let trunc = &valid[..valid.len() - 10];
    assert!(matches!(
        verify_and_extract_sections(trunc, &hmac_key, "gen1", CAPSULE_SCHEMA_ID).unwrap_err(),
        CapsuleError::LengthMismatch { .. }
    ));

    // 4. Trailing garbage bytes => LengthMismatch
    let mut trailing = valid.clone();
    trailing.extend_from_slice(&[0xDE, 0xAD]);
    assert!(matches!(
        verify_and_extract_sections(&trailing, &hmac_key, "gen1", CAPSULE_SCHEMA_ID).unwrap_err(),
        CapsuleError::LengthMismatch { .. }
    ));

    // 5. Wrong parent generation => WrongParentGen
    assert!(matches!(
        verify_and_extract_sections(&valid, &hmac_key, "gen99", CAPSULE_SCHEMA_ID).unwrap_err(),
        CapsuleError::WrongParentGen { .. }
    ));

    // 6. Non-finite NaN / Inf string or JSON rejected EVEN when freshly signed!
    let exec_nan = serde_json::json!({ "weights": ["NaN"] });
    assert!(matches!(
        serialize_capsule(&header, &exec_nan, &dev, &auth, &hmac_key).unwrap_err(),
        CapsuleError::NonFiniteFloat { .. }
    ));

    // Craft raw capsule with "NaN" string and valid SHA256+HMAC to prove verify rejects it!
    let mut raw_nan = valid[..valid.len() - TRAILER_LEN].to_vec();
    let needle = b"1.0";
    let pos = raw_nan.windows(needle.len()).position(|w| w == needle).unwrap();
    // Replace 1.0 (3 bytes) with NaN (3 bytes) inside JSON (invalid JSON) AND also test "NaN" string
    raw_nan[pos..pos + 3].copy_from_slice(b"NaN");
    let sha: [u8; 32] = Sha256::digest(&raw_nan).into();
    let mut mac = Hmac::<Sha256>::new_from_slice(&hmac_key).unwrap();
    mac.update(&sha);
    let hmac_bytes: [u8; 32] = mac.finalize().into_bytes().into();
    raw_nan.extend_from_slice(&sha);
    raw_nan.extend_from_slice(&hmac_bytes);
    assert!(matches!(
        verify_and_extract_sections(&raw_nan, &hmac_key, "gen1", CAPSULE_SCHEMA_ID).unwrap_err(),
        CapsuleError::InvalidJson { .. }
    ));

    // 7. Atomic restore leaves target untouched on failure!
    let mut machine = ExactS0Machine::instantiate(S0Config::default());
    machine.observe(sample_containers(), vec!["velk".into(), "nuf".into(), "zorp".into(), "dax".into()]);
    let before = machine.inspect_state();
    assert!(machine.restore_capsule(&tampered, &hmac_key, "gen0").is_err());
    assert_eq!(machine.inspect_state().l0_mask, before.l0_mask);
    assert_eq!(hex_encode(&verified.payload_sha256).len(), 64);
}

#[test]
fn split_vocab_pools_are_strictly_disjoint() {
    let pools = [
        TRAIN_VERBS,
        DEV_VERBS,
        SELECT_VERBS,
        CONFIRM_VERBS,
        STRESS_VERBS,
    ];
    let mut all = HashSet::new();
    let mut total = 0usize;
    for pool in pools {
        for &v in pool {
            total += 1;
            assert!(all.insert(v), "duplicate nonce verb across splits: {v}");
        }
    }
    assert_eq!(all.len(), total);
}

#[test]
fn cli_verify_and_eval_capsule_cold_subprocess() {
    let bin = env!("CARGO_BIN_EXE_ae01_cli");
    let dir = std::env::temp_dir().join("ae01_cli_cap_test");
    std::fs::create_dir_all(&dir).unwrap();

    let containers = sample_containers();
    let verbs: Vec<String> = vec!["velk".into(), "nuf".into(), "zorp".into(), "dax".into()];
    let mut map = HashMap::new();
    map.insert("velk".into(), VerbProgram::primitive(PrimKind::Copy));
    map.insert("nuf".into(), VerbProgram::primitive(PrimKind::Clear));
    map.insert("zorp".into(), VerbProgram::primitive(PrimKind::Swap));
    map.insert("dax".into(), VerbProgram::primitive(PrimKind::Move));

    let init = vec![StateVal::Alpha, StateVal::Beta, StateVal::Gamma, StateVal::Delta];
    let make_ev = |idx: usize, verb: &str, args: Vec<u8>| -> SupportEvent {
        let ast = InstructionAst {
            clauses: vec![Clause {
                condition: Condition::Always,
                action: ActionCall {
                    verb: verb.into(),
                    args,
                    negated: false,
                },
                otherwise: None,
            }],
        };
        let ren = render_ast(&ast, &containers, &verbs, TemplateFamily::TplA, None, idx).unwrap();
        let fin = execute_ast_with_mapping(&init, &ast, &map).unwrap();
        SupportEvent {
            event_id: format!("cli:ev{idx}:v1"),
            seq_idx: idx,
            source_authority: SourceAuthority::LawfulObserved,
            prompt_text: ren.prompt_text,
            initial_obs: obs_to_i8(&init.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>()),
            final_obs: Some(obs_to_i8(
                &fin.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>(),
            )),
            feedback_delay: 0,
            parsed_hint_d1_spans: ren.d1_spans,
            parsed_hint_d2_handles: ren.d2_handles,
            parsed_hint_d3_ast: ren.d3_ast,
        }
    };

    let mut m = ExactS0Machine::instantiate(S0Config::default());
    m.observe(containers.clone(), verbs.clone());
    m.acquire(&make_ev(0, "velk", vec![0, 1])).unwrap();
    m.acquire(&make_ev(1, "zorp", vec![0, 1])).unwrap();
    let hmac_key = [0x2Au8; 32];
    let hmac_hex = hex_encode(&hmac_key);
    let cap_bytes = m.extract_capsule(&hmac_key, "ae01_s0", "gen0", "m_cli").unwrap();
    let verified =
        verify_and_extract_sections(&cap_bytes, &hmac_key, "gen0", CAPSULE_SCHEMA_ID).unwrap();
    let sha_hex = hex_encode(&verified.payload_sha256);

    let cap_path = dir.join("test.aecap");
    std::fs::write(&cap_path, &cap_bytes).unwrap();

    // Cold CLI verify-capsule
    let out_v = std::process::Command::new(bin)
        .args([
            "verify-capsule",
            "--capsule",
            cap_path.to_str().unwrap(),
            "--hmac-hex",
            &hmac_hex,
            "--expected-sha",
            &sha_hex,
        ])
        .output()
        .unwrap();
    assert!(out_v.status.success(), "verify-capsule failed: {:?}", out_v);

    // Cold CLI eval-capsule-s0 with remaining acquisition + query
    let q_ast = InstructionAst {
        clauses: vec![Clause {
            condition: Condition::Always,
            action: ActionCall {
                verb: "nuf".into(),
                args: vec![2],
                negated: false,
            },
            otherwise: None,
        }],
    };
    let q_ren = render_ast(&q_ast, &containers, &verbs, TemplateFamily::TplA, None, 0).unwrap();
    let ev2 = make_ev(2, "dax", vec![0, 1]);
    let ep = alpine_ettin_ae01::world::Episode {
        episode_id: "cli_ep".into(),
        split: "AE-DEV".into(),
        level: "L0".into(),
        stratum: "standard".into(),
        template_family: "TPL_A".into(),
        skeleton_id: "s0".into(),
        vocab_signature: "dax+nuf+velk+zorp".into(),
        n_containers: 4,
        containers_meta: containers,
        nonce_verbs: verbs,
        eps_noise: 0.0,
        support_events: vec![ev2],
        feedback_events: vec![],
        query: QueryItem {
            query_id: "q_cli".into(),
            query_kind: QueryKind::Execution,
            prompt_text: q_ren.prompt_text,
            initial_obs: obs_to_i8(&init.iter().map(|&s| ObsVal::from_state(s)).collect::<Vec<_>>()),
            target_relation: None,
            parsed_hint_d1_spans: q_ren.d1_spans,
            parsed_hint_d2_handles: q_ren.d2_handles,
            parsed_hint_d3_ast: q_ren.d3_ast,
        },
        continuity_triplet: None,
        evaluator_only: alpine_ettin_ae01::world::EvaluatorOnly {
            hidden_mapping: HashMap::new(),
            hidden_composite_def: None,
            expected_world_states: vec![vec![1, 2, 0, 4]],
            expected_relational_label: None,
            is_identifiable: true,
            is_ambiguous_reference: false,
            multiworld_probes: vec![],
        },
    };
    let ep_path = dir.join("ep.json");
    std::fs::write(&ep_path, serde_json::to_string(&ep).unwrap()).unwrap();

    let out_e = std::process::Command::new(bin)
        .args([
            "eval-capsule-s0",
            "--capsule",
            cap_path.to_str().unwrap(),
            "--hmac-hex",
            &hmac_hex,
            "--episode",
            ep_path.to_str().unwrap(),
        ])
        .output()
        .unwrap();
    assert!(out_e.status.success(), "eval-capsule-s0 failed: {:?}", out_e);
    let pred_val: serde_json::Value = serde_json::from_slice(&out_e.stdout).unwrap();
    assert_eq!(pred_val["abstained"], false);
    assert_eq!(pred_val["expected_world_states"][0], serde_json::json!([1, 2, 0, 4]));

    let _ = std::fs::remove_dir_all(&dir);
}

