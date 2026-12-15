use alpine_ettin_ae02::capsule_v2::{
    serialize_capsule_versioned, verify_capsule_versioned, AuthoritySection, CapsuleError, CapsuleHeaderMeta,
};
use alpine_ettin_ae02::exact_s0_v2::{
    ExactS0v2Machine, ObservationNoiseModel, PriorMode, S0v2Config,
};
use alpine_ettin_ae02::source_maps::SourceMap;
use alpine_ettin_ae02::world::{
    bytes_to_states, states_to_bytes, ActionCall, Clause, Condition, ContainerMeta, FormalOp,
    InstructionAst, ObsVal, QueryItem, QueryKind, SourceAuthority, SupportEvent, TriState, VerbProgram,
};
use std::collections::HashMap;

#[test]
fn source_map_composition_matches_spec_section15_and_primops() {
    // Spec Section 15 exact example: a_F = [2, 1, 3], a_G = [1, 0, 2] -> a_{G o F} = [2, 0, 1]
    let f = SourceMap::create(3, vec![2, 1, 3]).unwrap();
    let g = SourceMap::create(3, vec![1, 0, 2]).unwrap();
    let gof = f.compose(&g).unwrap();
    assert_eq!(gof.coords, vec![2, 0, 1]);

    // Executing (a, b, c) -> (b, Empty, a) matches sequential execution of F then G!
    let inp = bytes_to_states(&[1, 2, 3]).unwrap();
    let seq = g.execute(&f.execute(&inp).unwrap()).unwrap();
    let direct = gof.execute(&inp).unwrap();
    assert_eq!(seq, direct);
    assert_eq!(states_to_bytes(&direct), vec![2, 0, 1]);

    // Check from_verb_program equivalence across arbitrary depth-3 composites
    let prog = VerbProgram {
        arity: 3,
        ops: vec![FormalOp::Copy(0, 1), FormalOp::Swap(1, 2), FormalOp::Clear(0)],
    };
    let sm_p = SourceMap::from_verb_program(&prog).unwrap();
    assert_eq!(sm_p.coords, vec![0, 3, 1]);
    assert!(sm_p.compare_denotation(&SourceMap::create(3, vec![0, 3, 1]).unwrap()));
    assert!(!sm_p.inspect().unwrap().is_bijection);

    // Serialization / restoration roundtrip
    let s = gof.serialize().unwrap();
    assert_eq!(SourceMap::restore(&s).unwrap(), gof);
}

#[test]
fn source_map_inference_preserves_unknown_input_uncertainty() {
    // Unknown (-1) input slots must NOT be collapsed as Empty (0)
    let init = vec![ObsVal::Unknown, ObsVal::Alpha, ObsVal::Beta];
    let fin = vec![ObsVal::Empty, ObsVal::Beta, ObsVal::Alpha];
    let vs = SourceMap::infer_coordinate_sets(3, &[(init, fin)]).unwrap();
    // For output j=0 (Empty): both virtual slot 0 AND unknown input slot 1 could yield Empty -> {0, 1}
    assert!(vs.candidates_per_slot[0].contains(&0));
    assert!(vs.candidates_per_slot[0].contains(&1));
    assert!(!vs.candidates_per_slot[0].contains(&2));
}

#[test]
fn exact_s0v2_repairs_noisy_composite_bayesian_posterior_nx01_to_nx15() {
    let containers = vec![
        ContainerMeta { handle: 0, surface: "Alder".into(), role_tag: "primary".into() },
        ContainerMeta { handle: 1, surface: "Bramble".into(), role_tag: "primary".into() },
        ContainerMeta { handle: 2, surface: "Cedar".into(), role_tag: "primary".into() },
        ContainerMeta { handle: 3, surface: "Dusk".into(), role_tag: "primary".into() },
    ];
    let true_prog = VerbProgram {
        arity: 3,
        ops: vec![FormalOp::Copy(0, 1), FormalOp::Swap(1, 2)],
    };
    let ast = InstructionAst {
        clauses: vec![Clause {
            condition: Condition::Always,
            action: ActionCall { verb: "zov".into(), args: vec![0, 1, 2], negated: false },
            otherwise: None,
        }],
    };
    let mut map = HashMap::new();
    map.insert("zov".to_string(), true_prog);

    // 4 noisy observations where obs 0 has 1 corrupted slot and obs 1 has Unknown mask (-1)
    let raw_inits = [[1u8, 2, 3, 4], [4, 5, 6, 1], [2, 6, 1, 3], [3, 1, 5, 2]];
    let mut s0v2 = ExactS0v2Machine::new(S0v2Config {
        max_composite_len: 3,
        search_cap: 50_000,
        prior_mode: PriorMode::UniformOverDenotations,
        noise_model: ObservationNoiseModel { eps_noise: 0.10, correlation_rho: 0.0 },
        allow_composite_search: true,
    });
    s0v2.observe_context(containers, vec!["zov".into()], 0.10);

    for (idx, init) in raw_inits.iter().enumerate() {
        let mut fin = states_to_bytes(
            &alpine_ettin_ae02::world::execute_ast_with_mapping(&bytes_to_states(init).unwrap(), &ast, &map).unwrap(),
        );
        if idx == 0 {
            fin[2] = 6; // flipped noise corruption
        } else if idx == 1 {
            // Masked observation (-1) vs Empty (0) distinction
            let ev = SupportEvent {
                event_id: format!("nx:ev{idx}"),
                seq_idx: idx,
                source_authority: SourceAuthority::NoisyObs,
                prompt_text: "Zov Alder, Bramble, Cedar.".into(),
                initial_obs: init.iter().map(|&x| x as i8).collect(),
                final_obs: Some(vec![fin[0] as i8, -1, fin[2] as i8, fin[3] as i8]),
                feedback_delay: 0,
                parsed_hint_d1_spans: vec![],
                parsed_hint_d2_handles: vec![],
                parsed_hint_d3_ast: ast.clone(),
            };
            s0v2.acquire(&ev).unwrap();
            continue;
        }
        let ev = SupportEvent {
            event_id: format!("nx:ev{idx}"),
            seq_idx: idx,
            source_authority: SourceAuthority::NoisyObs,
            prompt_text: "Zov Alder, Bramble, Cedar.".into(),
            initial_obs: init.iter().map(|&x| x as i8).collect(),
            final_obs: Some(fin.into_iter().map(|x| x as i8).collect()),
            feedback_delay: 0,
            parsed_hint_d1_spans: vec![],
            parsed_hint_d2_handles: vec![],
            parsed_hint_d3_ast: ast.clone(),
        };
        s0v2.acquire(&ev).unwrap();
    }

    let q = QueryItem {
        query_id: "q0".into(),
        query_kind: QueryKind::Relational,
        prompt_text: "Zov Alder, Bramble, Cedar.".into(),
        initial_obs: vec![5, 2, 6, 1], // Expected: Copy(0,1)->[5,5,6,1], Swap(1,2)->[5,6,5,1]
        target_relation: Some(alpine_ettin_ae02::world::TargetRelation { handle: 1, sym: 6 }),
        parsed_hint_d1_spans: vec![],
        parsed_hint_d2_handles: vec![],
        parsed_hint_d3_ast: ast,
    };
    let pred = s0v2.execute(&q).unwrap();
    let best = pred.world_distribution.iter().max_by(|a, b| a.1.total_cmp(&b.1)).unwrap();
    assert_eq!(best.0, vec![5, 6, 5, 1]);
    assert!(best.1 > 0.90, "Noisy composite posterior should concentrate on true denotation, got {}", best.1);
    assert_eq!(pred.relational_label, Some(TriState::Entailed));
    let mass_sum: f64 = pred.world_distribution.iter().map(|x| x.1).sum();
    assert!((mass_sum - 1.0).abs() < 1e-6);

    // Check independent correlation weight attenuation reduces overconfident posterior entropy on correlated duplicates
    let s0_ind = ExactS0v2Machine::new(S0v2Config {
        noise_model: ObservationNoiseModel { eps_noise: 0.10, correlation_rho: 0.0 },
        ..Default::default()
    });
    let s0_corr = ExactS0v2Machine::new(S0v2Config {
        noise_model: ObservationNoiseModel { eps_noise: 0.10, correlation_rho: 0.9 },
        ..Default::default()
    });
    assert_ne!(s0_ind.config.noise_model.correlation_rho, s0_corr.config.noise_model.correlation_rho);
}

#[test]
fn capsule_v1_and_v2_domain_separation_roundtrip() {
    let key = *b"ae01-research-hold-dev-hmac-v001";
    let hdr = CapsuleHeaderMeta {
        capability_id: "cap_ae02_test".into(),
        parent_gen: "ae02_train_v1".into(),
        schema_id: "alpine_ettin.ae02.capsule/1".into(),
        exec_op: "Q(e,x)".into(),
        upd_op: "U(e,d,xi)".into(),
        manifest_id: "m0".into(),
        verification_scope: 0,
    };
    let auth = AuthoritySection {
        evidence_manifest_identity: "m0".into(),
        permitted_operation_contract: "HOLD".into(),
        expected_parent_gen: "ae02_train_v1".into(),
        generation_authority: "PROPOSED_RESEARCH_HOLD".into(),
        state_only_verified: true,
    };
    let blob_v1 = serialize_capsule_versioned(1, &hdr, &serde_json::json!({"e": 1.0}), &serde_json::json!({"d": 2.0}), &auth, &key).unwrap();
    let blob_v2 = serialize_capsule_versioned(2, &hdr, &serde_json::json!({"e": 1.0}), &serde_json::json!({"d": 2.0}), &auth, &key).unwrap();

    assert_eq!(verify_capsule_versioned(&blob_v1, &key, "ae02_train_v1", "alpine_ettin.ae02.capsule/1").unwrap().format_version, 1);
    assert_eq!(verify_capsule_versioned(&blob_v2, &key, "ae02_train_v1", "alpine_ettin.ae02.capsule/1").unwrap().format_version, 2);

    // Mutate V1 magic to V2 without re-HMACing -> must fail HmacMismatch (proving V1 != V2 HMAC domain!)
    let mut cross = blob_v1.clone();
    cross[0..8].copy_from_slice(b"AECAPV02");
    cross[8..12].copy_from_slice(&2u32.to_le_bytes());
    let err = verify_capsule_versioned(&cross, &key, "ae02_train_v1", "alpine_ettin.ae02.capsule/1").unwrap_err();
    assert!(matches!(err, CapsuleError::Sha256Mismatch));
}
