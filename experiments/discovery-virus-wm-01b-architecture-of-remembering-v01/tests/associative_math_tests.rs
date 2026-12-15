//! Comprehensive Stage B4 Associative Mathematics & Negative Control Tests (`WB-NC33..WB-NC39`, `AM0..AM6`, `AM-A..AM-E`).

use discovery_virus_wm_01b::associative_register::{
    dot, l2_norm, run_all_b4_math_experiments, Am3WriteGate, Am5ScopedBank, Am6CombinationPolicy,
    Am6ExactPlusAssociativeCombiner, AmGPhysicalBudgetHelper, AssociativeConfig, AssociativeError,
    AssociativeRegister, ExactRegisterSignal, PayloadEncoding, ResidualChannelLayout, ScopeId,
    WriteAuthorization, WriteStatus, ZeroNormPolicy,
};

fn bits_slice(xs: &[f64]) -> Vec<u64> {
    xs.iter().map(|x| x.to_bits()).collect()
}

fn l2_err(a: &[f64], b: &[f64]) -> f64 {
    a.iter()
        .zip(b.iter())
        .map(|(&x, &y)| (x - y) * (x - y))
        .sum::<f64>()
        .sqrt()
}

#[test]
fn am0_through_am4_exact_algebraic_identities() {
    // AM0: S_{t+1} = S_t + beta_t v_t k_t^T
    let mut r0 = AssociativeRegister::with_dims(4, 3).unwrap();
    let k = [1.0, 2.0, -1.0, 0.5];
    let v = [2.0, -3.0, 1.5];
    r0.write_am0(&k, &v, 0.5).unwrap();
    // S k = 0.5 * ||k||^2 * v; ||k||^2 = 1 + 4 + 1 + 0.25 = 6.25
    let out0 = r0.read_raw(&k).unwrap();
    for i in 0..3 {
        assert!((out0[i] - 0.5 * 6.25 * v[i]).abs() <= 1e-13);
    }

    // AM1: S_{t+1} = (1 - delta) S_t + beta_t v_t k_t^T
    let mut r1 = AssociativeRegister::with_dims(4, 3).unwrap();
    let k1 = [1.0, 0.0, 0.0, 0.0];
    let k2 = [0.0, 1.0, 0.0, 0.0];
    let v1 = [1.0, 2.0, 3.0];
    let v2 = [-1.0, 0.5, 2.0];
    r1.write_am1(&k1, &v1, 0.2, 1.0).unwrap();
    r1.write_am1(&k2, &v2, 0.2, 1.0).unwrap();
    let out1 = r1.read_raw(&k1).unwrap();
    for i in 0..3 {
        assert!((out1[i] - 0.8 * v1[i]).abs() <= 1e-14);
    }

    // AM2 vs AM4 algebraic equivalence: AM4(eta=beta, gamma=beta) == AM2(beta)
    let mut r2 = AssociativeRegister::with_dims(4, 3).unwrap();
    let mut r4 = AssociativeRegister::with_dims(4, 3).unwrap();
    let ka = [0.6, 0.8, 0.0, 0.0];
    let kb = [0.3, 0.4, 0.866_025_403_784_438_6, 0.0];
    r2.write_am2(&ka, &v1, 0.7).unwrap();
    r2.write_am2(&kb, &v2, 0.45).unwrap();

    r4.erase_and_write_am4(&ka, &v1, 0.7, WriteAuthorization::Authorized { gamma_t: 0.7 })
        .unwrap();
    r4.erase_and_write_am4(&kb, &v2, 0.45, WriteAuthorization::Authorized { gamma_t: 0.45 })
        .unwrap();

    assert!(l2_err(r2.matrix_slice(), r4.matrix_slice()) <= 1e-14);
    assert!(r2.spectral_norm_estimate(64, 1e-12) <= r2.frobenius_norm() + 1e-12);
}

#[test]
fn wb_nc33_dimension_mismatch_rejected_without_mutation() {
    let mut reg = AssociativeRegister::with_dims(4, 3).unwrap();
    reg.write_am2(&[1.0, 0.0, 0.0, 0.0], &[1.0, -2.0, 3.0], 1.0)
        .unwrap();
    let before = bits_slice(reg.matrix_slice());

    assert!(matches!(
        reg.write_am2(&[1.0, 0.0], &[1.0, 2.0, 3.0], 1.0),
        Err(AssociativeError::DimensionMismatch { field: "k", .. })
    ));
    assert!(matches!(
        reg.write_am2(&[1.0, 0.0, 0.0, 0.0], &[1.0, 2.0], 1.0),
        Err(AssociativeError::DimensionMismatch { field: "v", .. })
    ));
    assert!(matches!(
        reg.read_raw(&[1.0, 0.0, 0.0]),
        Err(AssociativeError::DimensionMismatch { field: "q", .. })
    ));
    assert_eq!(bits_slice(reg.matrix_slice()), before);
}

#[test]
fn wb_nc34_parameter_domain_bounds_rejected_atomically() {
    let mut reg = AssociativeRegister::with_dims(4, 3).unwrap();
    let k = [1.0, 0.0, 0.0, 0.0];
    let v = [1.0, 1.0, 1.0];
    reg.write_am2(&k, &v, 1.0).unwrap();
    let before = bits_slice(reg.matrix_slice());

    assert!(matches!(
        reg.write_am1(&k, &v, -0.01, 1.0),
        Err(AssociativeError::InvalidParameter { name: "delta", .. })
    ));
    assert!(matches!(
        reg.write_am1(&k, &v, 1.01, 1.0),
        Err(AssociativeError::InvalidParameter { name: "delta", .. })
    ));
    assert!(matches!(
        reg.write_am2(&k, &v, -0.1),
        Err(AssociativeError::InvalidParameter { name: "beta_t", .. })
    ));
    assert!(matches!(
        reg.write_am3(
            &k,
            &v,
            Am3WriteGate {
                beta_t: 1.0,
                confidence: 1.2,
                reliability: 0.5
            }
        ),
        Err(AssociativeError::InvalidParameter {
            name: "confidence",
            ..
        })
    ));
    assert!(matches!(
        reg.erase_am4(&k, 1.5),
        Err(AssociativeError::InvalidParameter { name: "eta_t", .. })
    ));
    // Partial failure in erase_and_write_am4 must NOT apply erasure if gamma_t is invalid
    assert!(matches!(
        reg.erase_and_write_am4(&k, &v, 1.0, WriteAuthorization::Authorized { gamma_t: -0.5 }),
        Err(AssociativeError::InvalidParameter { name: "gamma_t", .. })
    ));
    assert_eq!(bits_slice(reg.matrix_slice()), before);
}

#[test]
fn wb_nc35_zero_norm_key_handling_skip_and_reject_and_zero_read() {
    let k_valid = [1.0, 0.0, 0.0, 0.0];
    let v_valid = [2.0, -1.0, 0.5];
    let k_zero = [0.0, 0.0, 0.0, 0.0];
    let k_sub_eps = [1e-15, -1e-15, 0.0, 0.0];

    // 1. SkipNoOp policy
    let mut reg_skip = AssociativeRegister::with_dims(4, 3).unwrap();
    reg_skip.write_am2(&k_valid, &v_valid, 1.0).unwrap();
    let before = bits_slice(reg_skip.matrix_slice());

    let rep0 = reg_skip.write_am0(&k_zero, &v_valid, 1.0).unwrap();
    let rep1 = reg_skip.write_am1(&k_zero, &v_valid, 0.25, 1.0).unwrap();
    let rep2 = reg_skip.write_am2(&k_sub_eps, &v_valid, 1.0).unwrap();
    let rep4 = reg_skip.erase_am4(&k_zero, 1.0).unwrap();
    assert_eq!(rep0.status, WriteStatus::SkippedZeroNormKey);
    assert_eq!(rep1.status, WriteStatus::SkippedZeroNormKey);
    assert_eq!(rep2.status, WriteStatus::SkippedZeroNormKey);
    assert_eq!(rep4.status, WriteStatus::SkippedZeroNormKey);
    assert_eq!(reg_skip.skipped_zero_norm_count(), 4);
    assert_eq!(bits_slice(reg_skip.matrix_slice()), before);

    // Zero-norm read returns exact zeros with zero state perturbation
    assert_eq!(reg_skip.read_raw(&k_zero).unwrap(), vec![0.0, 0.0, 0.0]);
    assert_eq!(
        reg_skip.read_normalized(&k_sub_eps).unwrap(),
        vec![0.0, 0.0, 0.0]
    );
    assert_eq!(bits_slice(reg_skip.matrix_slice()), before);

    // 2. RejectError policy
    let mut cfg = AssociativeConfig::new(4, 3);
    cfg.zero_norm_policy = ZeroNormPolicy::RejectError;
    let mut reg_rej = AssociativeRegister::new(cfg).unwrap();
    reg_rej.write_am2(&k_valid, &v_valid, 1.0).unwrap();
    let before_rej = bits_slice(reg_rej.matrix_slice());
    assert!(matches!(
        reg_rej.write_am2(&k_zero, &v_valid, 1.0),
        Err(AssociativeError::ZeroNormKey { .. })
    ));
    assert_eq!(bits_slice(reg_rej.matrix_slice()), before_rej);
}

#[test]
fn wb_nc36_non_finite_nan_inf_and_norm_overflow_rejected_without_corrupting_state() {
    let mut cfg = AssociativeConfig::new(4, 3);
    cfg.max_frobenius_norm = Some(10.0);
    let mut reg = AssociativeRegister::new(cfg).unwrap();
    let k = [1.0, 0.0, 0.0, 0.0];
    let v = [1.0, 2.0, 1.0];
    reg.write_am2(&k, &v, 1.0).unwrap();
    let before = bits_slice(reg.matrix_slice());

    // NaN / +Inf / -Inf in key, value, scalar, query
    assert!(matches!(
        reg.write_am2(&[1.0, f64::NAN, 0.0, 0.0], &v, 1.0),
        Err(AssociativeError::NonFiniteInput {
            field: "k",
            index: Some(1)
        })
    ));
    assert!(matches!(
        reg.write_am2(&k, &[1.0, f64::INFINITY, 0.0], 1.0),
        Err(AssociativeError::NonFiniteInput {
            field: "v",
            index: Some(1)
        })
    ));
    assert!(matches!(
        reg.write_am2(&k, &v, f64::NEG_INFINITY),
        Err(AssociativeError::NonFiniteInput {
            field: "beta_t",
            index: None
        })
    ));
    assert!(matches!(
        reg.read_raw(&[f64::NAN, 0.0, 0.0, 0.0]),
        Err(AssociativeError::NonFiniteInput {
            field: "q",
            index: Some(0)
        })
    ));

    // Overflow / norm-bound violation rolls back cleanly
    assert!(matches!(
        reg.write_am2(&[0.0, 1.0, 0.0, 0.0], &[15.0, 0.0, 0.0], 1.0),
        Err(AssociativeError::OverflowOrNormBoundExceeded { .. })
    ));
    assert!(matches!(
        reg.write_am0(&[0.0, 1.0, 0.0, 0.0], &[1e308, 0.0, 0.0], 1e10),
        Err(AssociativeError::OverflowOrNormBoundExceeded { .. })
    ));

    // Matrix state must remain bitwise identical after all rejected operations
    assert_eq!(bits_slice(reg.matrix_slice()), before);
}

#[test]
fn wb_nc37_am3_surprise_is_not_truth_and_read_gate_decoupling() {
    let mut reg = AssociativeRegister::with_dims(4, 3).unwrap();
    let k = [1.0, 0.0, 0.0, 0.0];
    let v_true = [1.0, 0.0, 0.0];
    let v_huge_surprise = [-50.0, 80.0, -30.0];

    reg.write_am3(
        &k,
        &v_true,
        Am3WriteGate {
            beta_t: 1.0,
            confidence: 1.0,
            reliability: 1.0,
        },
    )
    .unwrap();
    let before = bits_slice(reg.matrix_slice());

    // Zero reliability with massive surprise must NOT modify state
    let rep_r0 = reg
        .write_am3(
            &k,
            &v_huge_surprise,
            Am3WriteGate {
                beta_t: 1.0,
                confidence: 1.0,
                reliability: 0.0,
            },
        )
        .unwrap();
    assert_eq!(rep_r0.status, WriteStatus::SkippedZeroGate);
    assert!(rep_r0.surprise_l2 > 90.0);
    assert_eq!(rep_r0.effective_beta, 0.0);
    assert_eq!(bits_slice(reg.matrix_slice()), before);

    // Zero confidence with massive surprise must NOT modify state
    let rep_c0 = reg
        .write_am3(
            &k,
            &v_huge_surprise,
            Am3WriteGate {
                beta_t: 1.0,
                confidence: 0.0,
                reliability: 1.0,
            },
        )
        .unwrap();
    assert_eq!(rep_c0.status, WriteStatus::SkippedZeroGate);
    assert_eq!(bits_slice(reg.matrix_slice()), before);

    // Decoupled read gate g_t = 0 suppresses readback without altering state
    assert_eq!(
        reg.read_am3_gated(&k, 0.0, true).unwrap(),
        vec![0.0, 0.0, 0.0]
    );
    assert_eq!(
        reg.read_am3_gated(&k, 0.5, true).unwrap(),
        vec![0.5, 0.0, 0.0]
    );
    assert_eq!(bits_slice(reg.matrix_slice()), before);
}

#[test]
fn wb_nc38_am4_erasure_contraction_and_am5_scope_isolation() {
    // 1. AM4 selective erasure contraction & unauthorized write separation
    let mut reg = AssociativeRegister::with_dims(4, 3).unwrap();
    let k1 = [0.6, 0.8, 0.0, 0.0];
    let k_ortho = [-0.8, 0.6, 0.0, 0.0];
    let q_arb = [0.5, 0.5, 0.5, 0.5];
    let v1 = [2.0, -1.0, 0.5];
    let v_ortho = [0.0, 3.0, -2.0];
    let v_unauth = [9.0, 9.0, 9.0];

    reg.write_authorized_am4(&k1, &v1, WriteAuthorization::Authorized { gamma_t: 1.0 })
        .unwrap();
    reg.write_authorized_am4(
        &k_ortho,
        &v_ortho,
        WriteAuthorization::Authorized { gamma_t: 1.0 },
    )
    .unwrap();

    let ortho_before = reg.read_raw(&k_ortho).unwrap();
    let q_norm_before = l2_norm(&reg.read_raw(&q_arb).unwrap());

    let (e_rep, w_rep) = reg
        .erase_and_write_am4(&k1, &v_unauth, 0.75, WriteAuthorization::Unauthorized)
        .unwrap();
    assert_eq!(e_rep.status, WriteStatus::Applied);
    assert_eq!(w_rep.status, WriteStatus::ErasureOnlyUnauthorizedWrite);

    // S_tilde k1 == (1 - 0.75) * v1
    let k1_after = reg.read_raw(&k1).unwrap();
    for i in 0..3 {
        assert!((k1_after[i] - 0.25 * v1[i]).abs() <= 1e-14);
    }
    // Orthogonal direction untouched
    assert!(l2_err(&reg.read_raw(&k_ortho).unwrap(), &ortho_before) <= 1e-14);
    // Contraction on arbitrary q
    assert!(l2_norm(&reg.read_raw(&q_arb).unwrap()) <= q_norm_before + 1e-14);

    // 2. AM5 scope-conditioned reset leaves other scopes bitwise identical
    let cfg = AssociativeConfig::new(4, 3);
    let doc1 = ScopeId::Document(1);
    let doc2 = ScopeId::Document(2);
    let reg_scope = ScopeId::Regime(7);

    let mut bank = Am5ScopedBank::new(cfg, doc1).unwrap();
    bank.active_register_mut().write_am2(&k1, &v1, 1.0).unwrap();
    bank.transition_scope(doc2, false, false).unwrap();
    bank.active_register_mut()
        .write_am2(&k_ortho, &v_ortho, 1.0)
        .unwrap();
    bank.transition_scope(reg_scope, false, false).unwrap();
    bank.active_register_mut()
        .write_am2(&q_arb, &[1.0, 1.0, 1.0], 1.0)
        .unwrap();

    let doc2_bits = bits_slice(bank.register_for(doc2).unwrap().matrix_slice());
    let reg_bits = bits_slice(bank.register_for(reg_scope).unwrap().matrix_slice());

    let reset_rep = bank.reset_scope(doc1).unwrap();
    assert!(reset_rep.existed_before);
    assert_eq!(reset_rep.frobenius_after, 0.0);
    assert_eq!(bank.register_for(doc1).unwrap().frobenius_norm(), 0.0);
    assert_eq!(
        bits_slice(bank.register_for(doc2).unwrap().matrix_slice()),
        doc2_bits
    );
    assert_eq!(
        bits_slice(bank.register_for(reg_scope).unwrap().matrix_slice()),
        reg_bits
    );
}

#[test]
fn wb_nc39_ledger_byte_accounting_quantization_and_am6_combiner() {
    let mut reg = AssociativeRegister::with_dims(16, 6).unwrap();
    reg.write_am2(&[1.0; 16], &[1.2, -0.4, 0.8, 0.1, -0.6, 0.3], 1.0)
        .unwrap();

    for enc in [
        PayloadEncoding::F64,
        PayloadEncoding::F32,
        PayloadEncoding::QuantizedI16,
        PayloadEncoding::QuantizedI8,
    ] {
        let ledger = reg.ledger("TEST_LEDGER", enc, 128, 256, 64, 64);
        assert!(ledger.verify_accounting());
        assert_eq!(
            ledger.total_bytes(),
            ledger.matrix_payload_bytes
                + ledger.key_value_buffer_bytes
                + ledger.projection_encoder_table_bytes
                + ledger.auxiliary_lookup_dict_bytes
                + ledger.scratch_state_bytes
                + ledger.provenance_metadata_bytes
        );

        let qpay = reg.to_quantized_payload(enc).unwrap();
        assert_eq!(qpay.physical_bytes(), ledger.matrix_payload_bytes);
        let (max_abs, _) = qpay.reconstruction_errors(reg.matrix_slice());
        match enc {
            PayloadEncoding::F64 => assert_eq!(max_abs, 0.0),
            PayloadEncoding::F32 => assert!(max_abs <= 1e-6),
            PayloadEncoding::QuantizedI16 => assert!(max_abs <= 1e-4),
            PayloadEncoding::QuantizedI8 => assert!(max_abs <= 1e-2),
        }
    }

    // AM-G equal-budget dimension fitter
    let fitted =
        AmGPhysicalBudgetHelper::fit_key_dim_within_budget(6, PayloadEncoding::QuantizedI8, 512, 2048, 0, 16, 8)
            .unwrap();
    let fitted_ledger = AssociativeRegister::with_dims(fitted, 6)
        .unwrap()
        .ledger("FITTED", PayloadEncoding::QuantizedI8, 0, fitted * 16, 0, 64);
    assert!(AmGPhysicalBudgetHelper::verify_budget_match(&fitted_ledger, 2048).is_ok());

    // AM6 Exact + Associative Residual Combiner
    let policy = Am6CombinationPolicy {
        layout: ResidualChannelLayout::AllHeads6,
        residual_scale: 0.5,
        read_gate: 1.0,
        suppress_residual_on_exact_hit: true,
        max_residual_l2: Some(0.25),
    };
    let combiner = Am6ExactPlusAssociativeCombiner::new(policy).unwrap();

    let exact_hit = ExactRegisterSignal {
        exact_z_e: 1.5,
        exact_z_t: [0.2, 1.8, -0.5, 0.1],
        exact_z_u: 0.9,
        exact_witness_hit: true,
        exact_authority_weight: 1.0,
    };
    let out_hit = combiner
        .combine_with_query(&exact_hit, &reg, &[1.0; 16])
        .unwrap();
    assert!(out_hit.suppressed_by_exact);
    assert_eq!(out_hit.z_e, exact_hit.exact_z_e);
    assert_eq!(out_hit.z_t, exact_hit.exact_z_t);
    assert_eq!(out_hit.z_u, exact_hit.exact_z_u);

    let exact_miss = ExactRegisterSignal {
        exact_witness_hit: false,
        exact_authority_weight: 0.0,
        ..exact_hit
    };
    let out_miss = combiner
        .combine_with_query(&exact_miss, &reg, &[1.0; 16])
        .unwrap();
    assert!(!out_miss.suppressed_by_exact);
    assert!(out_miss.clamped);
    assert!(l2_norm(&out_miss.applied_residual_6) <= 0.25 + 1e-12);
}

#[test]
fn b4_controlled_synthetic_experiments_am_a_through_am_e_pass_all_identities() {
    let suite = run_all_b4_math_experiments().unwrap();

    // AM-A: AM0, AM2, AM3, AM4 preserve orthogonal u1 <= 1e-12; AM1 exhibits expected global decay error
    assert!(suite.am_a.basis_orthogonality_max_err <= 1e-13);
    for row in &suite.am_a.rows {
        if row.name.starts_with("AM1_") {
            assert!(!row.preserves_within_1e12);
            assert!((row.multi_ortho_u1_err_l2 - row.analytical_expected_err_l2).abs() <= 1e-12);
        } else {
            assert!(row.preserves_within_1e12, "failed {}", row.name);
        }
    }

    // AM-B: exact analytical Delta v_hat match <= 1e-14 and 0.35 -> 0.35
    assert!(suite.am_b.max_analytical_identity_err_l2 <= 1e-14);
    assert!((suite.am_b.cos_035_zero_state_delta_norm - 0.35).abs() <= 1e-14);
    assert_eq!(suite.am_b.rows.len(), 8);
    assert!(suite.am_b.rows[0].unrelated_ortho_perturbation_l2 <= 1e-14);

    // AM-C: order sensitivity & AM3 distractor resistance
    let am3_same = suite
        .am_c
        .rows
        .iter()
        .find(|r| {
            r.key_regime == "SAME_KEY_COS_1_0" && r.comparator == "AM3_RELIABILITY_GATED_A95_B05"
        })
        .unwrap();
    assert_eq!(am3_same.winner_ab, "A");
    assert_eq!(am3_same.winner_ba, "A");
    assert!(!am3_same.order_flipped);

    // AM-D: idle gaps preserve exact/AM2/AM4 while AM1 decays monotonically
    let am2_ortho_512 = suite
        .am_d
        .rows
        .iter()
        .find(|r| {
            r.gap_regime == "ORTHOGONAL_WRITES"
                && r.gap_g == 512
                && r.comparator == "AM2_DELTA_1_0"
        })
        .unwrap();
    assert!(am2_ortho_512.target_err_l2 <= 1e-12);
    let am1_idle_512 = suite
        .am_d
        .rows
        .iter()
        .find(|r| {
            r.gap_regime == "IDLE_NO_WRITES"
                && r.gap_g == 512
                && r.comparator == "AM1_DECAY_0_02"
        })
        .unwrap();
    assert!(am1_idle_512.target_err_l2 > 0.99);

    // AM-E: equal/lower physical byte budget & cross-surface transfer
    for row in &suite.am_e.rows {
        assert!(row.ledger.verify_accounting());
        assert!(row.ledger.total_bytes() <= suite.am_e.exact_alias_budget_bytes);
    }
    let noisy_am3 = suite
        .am_e
        .rows
        .iter()
        .find(|r| {
            r.regime == "NOISY_DISTRACTOR_WITNESS" && r.comparator == "AM3_RELIABILITY_GATED"
        })
        .unwrap();
    let noisy_exact = suite
        .am_e
        .rows
        .iter()
        .find(|r| {
            r.regime == "NOISY_DISTRACTOR_WITNESS" && r.comparator == "EXACT_ALIAS_ACQ_MATCHED"
        })
        .unwrap();
    assert!(noisy_am3.unseen_transfer_acc > noisy_exact.unseen_transfer_acc);
    let _ = dot(&[1.0], &[1.0]);
}
