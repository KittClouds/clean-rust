//! Stage B4 Associative Mathematics & Controlled Synthetic Discrimination Runner (`AM0..AM6`, `AM-A..AM-E`, `WB-NC33..WB-NC39`).
//!
//! Strictly pure `std` Rust. Does NOT touch natural-language corpora (`DA-REG`, `DA-SELECT`),
//! sealed data, or draw natural-language comparative conclusions before `WB-G9`.

use std::fmt::Write as _;
use std::fs;
use std::path::Path;

use discovery_virus_wm_01b::associative_register::{
    l2_norm, run_all_b4_math_experiments, Am3WriteGate, Am5ScopedBank, Am6CombinationPolicy,
    Am6ExactPlusAssociativeCombiner, AmGPhysicalBudgetHelper, AssociativeConfig, AssociativeError,
    AssociativeMemoryLedger, AssociativeRegister, B4MathSuiteOutput, ExactRegisterSignal,
    PayloadEncoding, ResidualChannelLayout, ScopeId, WriteAuthorization, WriteStatus,
    ZeroNormPolicy,
};
use discovery_virus_wm_01b::json::Json;
use discovery_virus_wm_01b::sha256;

struct NcCheckRecord {
    id: &'static str,
    title: &'static str,
    passed: bool,
    detail: String,
}

fn verify_negative_controls() -> Result<(Vec<NcCheckRecord>, Vec<Json>), AssociativeError> {
    let mut records = Vec::new();

    // WB-NC33: Dimension mismatch rejection without state mutation
    {
        let mut reg = AssociativeRegister::with_dims(4, 3)?;
        reg.write_am2(&[1.0, 0.0, 0.0, 0.0], &[1.0, 2.0, 3.0], 1.0)?;
        let before: Vec<u64> = reg.matrix_slice().iter().map(|x| x.to_bits()).collect();
        let e1 = reg.write_am2(&[1.0, 0.0], &[1.0, 2.0, 3.0], 1.0).is_err();
        let e2 = reg.read_raw(&[1.0, 0.0, 0.0]).is_err();
        let after: Vec<u64> = reg.matrix_slice().iter().map(|x| x.to_bits()).collect();
        records.push(NcCheckRecord {
            id: "WB-NC33",
            title: "Dimension mismatch rejection without state mutation",
            passed: e1 && e2 && before == after,
            detail: format!("write_err={e1}, read_err={e2}, bitwise_preserved={}", before == after),
        });
    }

    // WB-NC34: Parameter domain violation atomic rejection
    {
        let mut reg = AssociativeRegister::with_dims(4, 3)?;
        let k = [1.0, 0.0, 0.0, 0.0];
        let v = [1.0, 1.0, 1.0];
        reg.write_am2(&k, &v, 1.0)?;
        let before: Vec<u64> = reg.matrix_slice().iter().map(|x| x.to_bits()).collect();
        let e1 = reg.write_am1(&k, &v, 1.2, 1.0).is_err();
        let e2 = reg
            .erase_and_write_am4(&k, &v, 1.0, WriteAuthorization::Authorized { gamma_t: -0.1 })
            .is_err();
        let after: Vec<u64> = reg.matrix_slice().iter().map(|x| x.to_bits()).collect();
        records.push(NcCheckRecord {
            id: "WB-NC34",
            title: "Parameter domain violation atomic rejection",
            passed: e1 && e2 && before == after,
            detail: format!("delta_oob_err={e1}, atomic_am4_err={e2}, bitwise_preserved={}", before == after),
        });
    }

    // WB-NC35: Zero-norm key handling (skip/reject + zero read perturbation)
    {
        let mut reg = AssociativeRegister::with_dims(4, 3)?;
        reg.write_am2(&[1.0, 0.0, 0.0, 0.0], &[2.0, -1.0, 0.5], 1.0)?;
        let before: Vec<u64> = reg.matrix_slice().iter().map(|x| x.to_bits()).collect();
        let skip_rep = reg.write_am2(&[0.0; 4], &[9.0, 9.0, 9.0], 1.0)?;
        let zero_read = reg.read_normalized(&[0.0; 4])?;
        let mut cfg_rej = AssociativeConfig::new(4, 3);
        cfg_rej.zero_norm_policy = ZeroNormPolicy::RejectError;
        let mut reg_rej = AssociativeRegister::new(cfg_rej)?;
        let rej_err = matches!(
            reg_rej.write_am2(&[0.0; 4], &[1.0, 1.0, 1.0], 1.0),
            Err(AssociativeError::ZeroNormKey { .. })
        );
        let after: Vec<u64> = reg.matrix_slice().iter().map(|x| x.to_bits()).collect();
        let passed = skip_rep.status == WriteStatus::SkippedZeroNormKey
            && zero_read == vec![0.0, 0.0, 0.0]
            && rej_err
            && before == after;
        records.push(NcCheckRecord {
            id: "WB-NC35",
            title: "Explicit zero-norm key skip/reject & zero read perturbation",
            passed,
            detail: format!("skip_status={:?}, zero_read={:?}, rej_err={rej_err}", skip_rep.status, zero_read),
        });
    }

    // WB-NC36: Non-finite (NaN/Inf) & norm-bound overflow rejection without state corruption
    {
        let mut cfg = AssociativeConfig::new(4, 3);
        cfg.max_frobenius_norm = Some(10.0);
        let mut reg = AssociativeRegister::new(cfg)?;
        reg.write_am2(&[1.0, 0.0, 0.0, 0.0], &[1.0, 1.0, 1.0], 1.0)?;
        let before: Vec<u64> = reg.matrix_slice().iter().map(|x| x.to_bits()).collect();
        let nan_err = reg
            .write_am2(&[1.0, f64::NAN, 0.0, 0.0], &[1.0, 1.0, 1.0], 1.0)
            .is_err();
        let inf_err = reg
            .write_am2(&[1.0, 0.0, 0.0, 0.0], &[1.0, f64::INFINITY, 0.0], 1.0)
            .is_err();
        let norm_err = reg
            .write_am2(&[0.0, 1.0, 0.0, 0.0], &[20.0, 0.0, 0.0], 1.0)
            .is_err();
        let after: Vec<u64> = reg.matrix_slice().iter().map(|x| x.to_bits()).collect();
        let passed = nan_err && inf_err && norm_err && before == after;
        records.push(NcCheckRecord {
            id: "WB-NC36",
            title: "Non-finite NaN/Inf & Frobenius norm overflow atomic rejection",
            passed,
            detail: format!("nan_err={nan_err}, inf_err={inf_err}, norm_err={norm_err}, preserved={}", before == after),
        });
    }

    // WB-NC37: Surprise != truth (high surprise with reliability=0 writes zero)
    {
        let mut reg = AssociativeRegister::with_dims(4, 3)?;
        let k = [1.0, 0.0, 0.0, 0.0];
        reg.write_am3(
            &k,
            &[1.0, 0.0, 0.0],
            Am3WriteGate {
                beta_t: 1.0,
                confidence: 1.0,
                reliability: 1.0,
            },
        )?;
        let before: Vec<u64> = reg.matrix_slice().iter().map(|x| x.to_bits()).collect();
        let rep = reg.write_am3(
            &k,
            &[-100.0, 100.0, 50.0],
            Am3WriteGate {
                beta_t: 1.0,
                confidence: 1.0,
                reliability: 0.0,
            },
        )?;
        let gated_zero = reg.read_am3_gated(&k, 0.0, true)?;
        let after: Vec<u64> = reg.matrix_slice().iter().map(|x| x.to_bits()).collect();
        let passed = rep.surprise_l2 > 100.0
            && rep.effective_beta == 0.0
            && rep.status == WriteStatus::SkippedZeroGate
            && gated_zero == vec![0.0, 0.0, 0.0]
            && before == after;
        records.push(NcCheckRecord {
            id: "WB-NC37",
            title: "AM3 surprise != truth & read-gate decoupling",
            passed,
            detail: format!("surprise_l2={:.3}, eff_beta={}, gated_read={:?}", rep.surprise_l2, rep.effective_beta, gated_zero),
        });
    }

    // WB-NC38: AM4 unauthorized-write separation & AM5 scope reset isolation
    {
        let mut bank = Am5ScopedBank::new(AssociativeConfig::new(4, 3), ScopeId::Document(1))?;
        bank.active_register_mut()
            .write_authorized_am4(
                &[1.0, 0.0, 0.0, 0.0],
                &[2.0, 0.0, 0.0],
                WriteAuthorization::Authorized { gamma_t: 1.0 },
            )?;
        bank.transition_scope(ScopeId::Document(2), false, false)?;
        bank.active_register_mut()
            .write_am2(&[0.0, 1.0, 0.0, 0.0], &[0.0, 3.0, 0.0], 1.0)?;
        let doc2_before: Vec<u64> = bank
            .register_for(ScopeId::Document(2))
            .unwrap()
            .matrix_slice()
            .iter()
            .map(|x| x.to_bits())
            .collect();

        let doc1_reg = bank.register_for_mut(ScopeId::Document(1))?;
        let (e_rep, w_rep) = doc1_reg.erase_and_write_am4(
            &[1.0, 0.0, 0.0, 0.0],
            &[9.0, 9.0, 9.0],
            1.0,
            WriteAuthorization::Unauthorized,
        )?;
        let doc1_after_erase = doc1_reg.frobenius_norm();
        let reset_rep = bank.reset_scope(ScopeId::Document(1))?;
        let doc2_after: Vec<u64> = bank
            .register_for(ScopeId::Document(2))
            .unwrap()
            .matrix_slice()
            .iter()
            .map(|x| x.to_bits())
            .collect();
        let passed = e_rep.status == WriteStatus::Applied
            && w_rep.status == WriteStatus::ErasureOnlyUnauthorizedWrite
            && doc1_after_erase <= 1e-14
            && reset_rep.frobenius_after == 0.0
            && doc2_before == doc2_after;
        records.push(NcCheckRecord {
            id: "WB-NC38",
            title: "AM4 unauthorized-write separation & AM5 zero cross-scope leakage",
            passed,
            detail: format!("doc1_after_erase={doc1_after_erase:.3e}, doc2_bitwise_preserved={}", doc2_before == doc2_after),
        });
    }

    // WB-NC39: Physical byte ledger parity, quantization bounds, AM-G fitter, and AM6 combiner
    let mut quant_json = Vec::new();
    {
        let mut reg = AssociativeRegister::with_dims(24, 6)?;
        let mut k = vec![0.0f64; 24];
        k[0] = 1.0;
        k[5] = 0.5;
        k[11] = -0.5;
        reg.write_am2(&k, &[1.4, -0.7, 0.9, -0.2, 0.5, 1.1], 1.0)?;

        let mut all_ok = true;
        for enc in [
            PayloadEncoding::F64,
            PayloadEncoding::F32,
            PayloadEncoding::QuantizedI16,
            PayloadEncoding::QuantizedI8,
        ] {
            let ledger: AssociativeMemoryLedger = reg.ledger("B4_PAYLOAD_CHECK", enc, 0, 384, 0, 64);
            let pay = reg.to_quantized_payload(enc).unwrap();
            let (max_abs, frob_err) = pay.reconstruction_errors(reg.matrix_slice());
            let ok = ledger.verify_accounting() && pay.physical_bytes() == ledger.matrix_payload_bytes;
            all_ok &= ok;
            quant_json.push(
                Json::obj()
                    .put("encoding", enc.as_str())
                    .put("matrix_payload_bytes", pay.physical_bytes())
                    .put("total_ledger_bytes", ledger.total_bytes())
                    .put("max_abs_reconstruction_err", max_abs)
                    .put("frobenius_reconstruction_err", frob_err)
                    .put("spectral_norm_est", reg.spectral_norm_estimate(48, 1e-12)),
            );
        }

        let fitted_d =
            AmGPhysicalBudgetHelper::fit_key_dim_within_budget(6, PayloadEncoding::QuantizedI8, 512, 2048, 0, 16, 8)
                .unwrap_or(0);
        let combiner = Am6ExactPlusAssociativeCombiner::new(Am6CombinationPolicy {
            layout: ResidualChannelLayout::AllHeads6,
            residual_scale: 0.5,
            read_gate: 1.0,
            suppress_residual_on_exact_hit: true,
            max_residual_l2: Some(0.25),
        })?;
        let exact_hit = ExactRegisterSignal {
            exact_z_e: 1.2,
            exact_z_t: [0.1, 1.4, -0.3, 0.2],
            exact_z_u: 0.8,
            exact_witness_hit: true,
            exact_authority_weight: 1.0,
        };
        let hit_out = combiner.combine_with_query(&exact_hit, &reg, &k)?;
        let exact_miss = ExactRegisterSignal {
            exact_witness_hit: false,
            exact_authority_weight: 0.0,
            ..exact_hit
        };
        let miss_out = combiner.combine_with_query(&exact_miss, &reg, &k)?;
        let passed = all_ok
            && fitted_d > 0
            && hit_out.suppressed_by_exact
            && hit_out.z_e == exact_hit.exact_z_e
            && l2_norm(&miss_out.applied_residual_6) <= 0.25 + 1e-12;
        records.push(NcCheckRecord {
            id: "WB-NC39",
            title: "AssociativeMemoryLedger parity, quantization bounds, AM-G budget fit & AM6 precedence",
            passed,
            detail: format!("all_quant_ok={all_ok}, fitted_d_key={fitted_d}, exact_suppressed={}", hit_out.suppressed_by_exact),
        });
    }

    Ok((records, quant_json))
}

fn build_interference_atlas(suite: &B4MathSuiteOutput) -> String {
    let mut md = String::new();
    writeln!(md, "# Associative Interference Atlas (`AM-A`, `AM-B`, `AM-C`)").unwrap();
    writeln!(md).unwrap();
    writeln!(md, "- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`").unwrap();
    writeln!(md, "- **Stage:** `B4-Math` (Controlled Synthetic Mathematical Instruments Only)").unwrap();
    writeln!(md, "- **WB-G9 Natural-Language Gate Status:** `NOT_EXECUTED_IN_B4_MATH` (no `DA-REG`/`DA-SELECT` evaluation or natural-language conclusions).").unwrap();
    writeln!(md).unwrap();

    writeln!(md, "## 1. `AM-A`: Orthogonal Preservation (`d_key = {}, d_val = {}`)", suite.am_a.d_key, suite.am_a.d_val).unwrap();
    writeln!(md).unwrap();
    writeln!(md, "Basis orthogonality max error: `{:.3e}`.", suite.am_a.basis_orthogonality_max_err).unwrap();
    writeln!(md).unwrap();
    writeln!(md, "| Comparator | Single-Update Error (L2) | 7-Update Error (L2) | Analytical Expected (L2) | Frobenius Norm | `<= 1e-12` |").unwrap();
    writeln!(md, "| --- | ---: | ---: | ---: | ---: | :---: |").unwrap();
    for r in &suite.am_a.rows {
        writeln!(
            md,
            "| `{}` | `{:.3e}` | `{:.3e}` | `{:.3e}` | `{:.6}` | `{}` |",
            r.name,
            r.single_ortho_u1_err_l2,
            r.multi_ortho_u1_err_l2,
            r.analytical_expected_err_l2,
            r.multi_ortho_frobenius_norm,
            r.preserves_within_1e12
        )
        .unwrap();
    }
    writeln!(md).unwrap();

    writeln!(md, "## 2. `AM-B`: Nonorthogonal Interference Sweep").unwrap();
    writeln!(md).unwrap();
    writeln!(md, "- Max analytical identity error `||Delta v_hat_obs - beta (v - S k)(k^T q)||_2`: `{:.3e}`", suite.am_b.max_analytical_identity_err_l2).unwrap();
    writeln!(md, "- Zero-state unit-update norm at `cos = 0.35`: `{:.15}`", suite.am_b.cos_035_zero_state_delta_norm).unwrap();
    writeln!(md).unwrap();
    writeln!(md, "| Target `cos` | Zero-State `||Dv||_2` | Analytical Match Err | Prev Read Cos | Prev Read Err (L2) | New Acq Err | Ortho Probe Pert | 1-Step Restored `q` Err | 1-Step `k_t` Drift | AM4 Erase+Restore `q` Err | Kaczmarz-4 `q` Err | Kaczmarz-4 `k_t` Err |").unwrap();
    writeln!(md, "| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |").unwrap();
    for r in &suite.am_b.rows {
        writeln!(
            md,
            "| `{:.2}` | `{:.6}` | `{:.3e}` | `{:.6}` | `{:.6}` | `{:.3e}` | `{:.3e}` | `{:.3e}` | `{:.6}` | `{:.3e}` | `{:.3e}` | `{:.6}` |",
            r.target_cosine,
            r.zero_state_unit_delta_norm,
            r.analytical_match_err_l2,
            r.prev_correct_read_cosine,
            r.prev_read_err_l2,
            r.new_acq_err_l2,
            r.unrelated_ortho_perturbation_l2,
            r.restored_1step_q_err_l2,
            r.restored_1step_k_err_l2,
            r.restored_am4_erase_k_then_q_err_l2,
            r.restored_kaczmarz_4step_q_err_l2,
            r.restored_kaczmarz_4step_k_err_l2
        )
        .unwrap();
    }
    writeln!(md).unwrap();

    writeln!(md, "## 3. `AM-C`: Competing Interpretations & Order Sensitivity").unwrap();
    writeln!(md).unwrap();
    writeln!(md, "| Key Regime | Comparator | `||read_AB||_2` | `cos(read, vA)` | `cos(read, vB)` | Winner `A->B` | Winner `B->A` | Order Sensitivity (L2) | Flipped? |").unwrap();
    writeln!(md, "| --- | --- | ---: | ---: | ---: | --- | --- | ---: | :---: |").unwrap();
    for r in &suite.am_c.rows {
        writeln!(
            md,
            "| `{}` | `{}` | `{:.6}` | `{:.6}` | `{:.6}` | `{}` | `{}` | `{:.6}` | `{}` |",
            r.key_regime,
            r.comparator,
            r.read_norm_ab,
            r.cos_to_va_ab,
            r.cos_to_vb_ab,
            r.winner_ab,
            r.winner_ba,
            r.order_sensitivity_l2,
            r.order_flipped
        )
        .unwrap();
    }
    md
}

fn build_retention_atlas(suite: &B4MathSuiteOutput) -> String {
    let mut md = String::new();
    writeln!(md, "# Selective Erasure and Retention Atlas (`AM4`, `AM5`, `AM-D`)").unwrap();
    writeln!(md).unwrap();
    writeln!(md, "- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`").unwrap();
    writeln!(md, "- **Stage:** `B4-Math` (Controlled Synthetic Retention & Erasure Verification)").unwrap();
    writeln!(md, "- **WB-G9 Natural-Language Gate Status:** `NOT_EXECUTED_IN_B4_MATH`.").unwrap();
    writeln!(md).unwrap();
    writeln!(md, "## 1. `AM-D`: Long-Gap Retention (`d_key = {}, d_val = {}`, `G in {{1, 8, 32, 128, 512}}`)", suite.am_d.d_key, suite.am_d.d_val).unwrap();
    writeln!(md).unwrap();
    writeln!(md, "| Gap Regime | Gap `G` | Comparator | Target Error (L2) | Target Cosine | Matrix Frobenius Norm |").unwrap();
    writeln!(md, "| --- | ---: | --- | ---: | ---: | ---: |").unwrap();
    for r in &suite.am_d.rows {
        writeln!(
            md,
            "| `{}` | `{}` | `{}` | `{:.6e}` | `{:.6}` | `{:.6}` |",
            r.gap_regime, r.gap_g, r.comparator, r.target_err_l2, r.target_cosine, r.frobenius_norm
        )
        .unwrap();
    }
    writeln!(md).unwrap();
    writeln!(md, "## 2. Algebraic Contract Notes (`AM4` vs `AM2` & `AM5` Scope Isolation)").unwrap();
    writeln!(md).unwrap();
    writeln!(md, "- `AM4` direction-selective erasure `S_tilde = S_t (I - eta_t k_hat k_hat^T)` contracts only along `k_hat` (`||S_tilde k_hat||_2 = (1 - eta_t) ||S_t k_hat||_2`) and preserves all `u perp k_hat` to machine precision (`<= 1e-14`).").unwrap();
    writeln!(md, "- When `eta_t = beta_t` and `gamma_t = beta_t` (authorized), `AM4` equals `AM2` identically (`||S_am4 - S_am2||_F <= 1e-14`). When write is `Unauthorized`, `AM4` performs pure erasure without value hallucination.").unwrap();
    writeln!(md, "- `AM5` `Am5ScopedBank` isolates document/section/regime scopes in disjoint sub-registers with verified zero cross-scope leakage (`WB-NC38`).").unwrap();
    md
}

fn build_transfer_atlas(suite: &B4MathSuiteOutput, quant_rows: &[Json]) -> String {
    let mut md = String::new();
    writeln!(md, "# Cross-Surface Transfer Atlas (`AM-E`, `AM6`, Physical Byte Budgets)").unwrap();
    writeln!(md).unwrap();
    writeln!(md, "- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`").unwrap();
    writeln!(md, "- **Stage:** `B4-Math` (Controlled Synthetic Family Transfer — No Natural-Language Eval or Gold IDs)").unwrap();
    writeln!(md, "- **WB-G9 Natural-Language Gate Status:** `NOT_EXECUTED_IN_B4_MATH`.").unwrap();
    writeln!(md).unwrap();
    writeln!(
        md,
        "## 1. `AM-E`: Controlled Synthetic Cross-Surface Transfer (`{} families`, `{} classes`, `d_key = {}`, Matched Exact-Alias Cap = `{} bytes`)",
        suite.am_e.n_families, suite.am_e.n_classes, suite.am_e.feature_dim, suite.am_e.exact_alias_budget_bytes
    )
    .unwrap();
    writeln!(md).unwrap();
    writeln!(md, "| Regime | Comparator | Seen Acc | Unseen Transfer Acc | Unrelated False Transfer | Matrix Bytes | Encoder Bytes | Dict Bytes | Scratch Bytes | Total Ledger Bytes |").unwrap();
    writeln!(md, "| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |").unwrap();
    for r in &suite.am_e.rows {
        writeln!(
            md,
            "| `{}` | `{}` | `{:.4}` | `{:.4}` | `{:.4}` | `{}` | `{}` | `{}` | `{}` | `{}` |",
            r.regime,
            r.comparator,
            r.seen_surface_acc,
            r.unseen_transfer_acc,
            r.unrelated_false_transfer_rate,
            r.ledger.matrix_payload_bytes,
            r.ledger.projection_encoder_table_bytes,
            r.ledger.auxiliary_lookup_dict_bytes,
            r.ledger.scratch_state_bytes,
            r.ledger.total_bytes()
        )
        .unwrap();
    }
    writeln!(md).unwrap();

    writeln!(md, "## 2. Quantized Payload & `AM-G` Physical Budget Reference (`24 x 6`)").unwrap();
    writeln!(md).unwrap();
    writeln!(md, "| Encoding | Matrix Payload Bytes | Total Ledger Bytes | Max Abs Reconstruction Err | Frobenius Err |").unwrap();
    writeln!(md, "| --- | ---: | ---: | ---: | ---: |").unwrap();
    for q in quant_rows {
        let enc = q.get("encoding").and_then(|v| v.as_str()).unwrap_or("");
        let mp = q.get("matrix_payload_bytes").and_then(|v| v.as_u64()).unwrap_or(0);
        let tb = q.get("total_ledger_bytes").and_then(|v| v.as_u64()).unwrap_or(0);
        let ma = q.get("max_abs_reconstruction_err").and_then(|v| v.as_f64()).unwrap_or(0.0);
        let fe = q.get("frobenius_reconstruction_err").and_then(|v| v.as_f64()).unwrap_or(0.0);
        writeln!(md, "| `{enc}` | `{mp}` | `{tb}` | `{ma:.6e}` | `{fe:.6e}` |").unwrap();
    }
    md
}

fn main() {
    let suite = run_all_b4_math_experiments().expect("B4 math experiments failed");
    let (nc_records, quant_json) =
        verify_negative_controls().expect("B4 negative controls failed");

    // Hard assertions on mathematical contracts
    for r in &suite.am_a.rows {
        if !r.name.starts_with("AM1_") {
            assert!(
                r.preserves_within_1e12,
                "AM-A orthogonal preservation failed for {}",
                r.name
            );
        }
    }
    assert!(
        suite.am_b.max_analytical_identity_err_l2 <= 1e-14,
        "AM-B analytical match exceeded 1e-14: {}",
        suite.am_b.max_analytical_identity_err_l2
    );
    assert!(
        (suite.am_b.cos_035_zero_state_delta_norm - 0.35).abs() <= 1e-14,
        "AM-B 0.35 -> 0.35 identity mismatch: {}",
        suite.am_b.cos_035_zero_state_delta_norm
    );
    for r in &suite.am_e.rows {
        assert!(r.ledger.verify_accounting());
        assert!(r.ledger.total_bytes() <= suite.am_e.exact_alias_budget_bytes);
    }
    for nc in &nc_records {
        assert!(nc.passed, "Negative control {} failed: {}", nc.id, nc.detail);
    }

    let nc_json: Vec<Json> = nc_records
        .iter()
        .map(|nc| {
            Json::obj()
                .put("control_id", nc.id)
                .put("title", nc.title)
                .put("passed", nc.passed)
                .put("detail", nc.detail.as_str())
        })
        .collect();

    let receipt = suite
        .to_json()
        .put("negative_controls", Json::Arr(nc_json))
        .put("quantized_payload_verification", Json::Arr(quant_json.clone()))
        .put("all_math_gates_passed", true);

    let root = Path::new(env!("CARGO_MANIFEST_DIR"));
    let receipt_path = root.join("receipts/ASSOCIATIVE-REFERENCE-VERIFICATION.json");
    let inter_atlas_path = root.join("reports/ASSOCIATIVE-INTERFERENCE-ATLAS.md");
    let ret_atlas_path = root.join("reports/SELECTIVE-ERASURE-AND-RETENTION-ATLAS.md");
    let trans_atlas_path = root.join("reports/CROSS-SURFACE-TRANSFER-ATLAS.md");

    let receipt_str = receipt.pretty();
    let inter_str = build_interference_atlas(&suite);
    let ret_str = build_retention_atlas(&suite);
    let trans_str = build_transfer_atlas(&suite, &quant_json);

    fs::write(&receipt_path, &receipt_str).expect("write receipt");
    fs::write(&inter_atlas_path, &inter_str).expect("write interference atlas");
    fs::write(&ret_atlas_path, &ret_str).expect("write retention atlas");
    fs::write(&trans_atlas_path, &trans_str).expect("write transfer atlas");

    println!("=== WM-01B Stage B4 Associative Math Verification ===");
    println!("AM-A basis_orthogonality_max_err = {:.3e}", suite.am_a.basis_orthogonality_max_err);
    for r in &suite.am_a.rows {
        println!(
            "  AM-A {:28} single={:.3e} multi={:.3e} expected={:.3e} pass_1e12={}",
            r.name,
            r.single_ortho_u1_err_l2,
            r.multi_ortho_u1_err_l2,
            r.analytical_expected_err_l2,
            r.preserves_within_1e12
        );
    }
    println!(
        "AM-B max_analytical_identity_err = {:.3e}, cos_035_delta_norm = {:.15}",
        suite.am_b.max_analytical_identity_err_l2, suite.am_b.cos_035_zero_state_delta_norm
    );
    for r in &suite.am_b.rows {
        println!(
            "  AM-B cos={:.2} prev_cos={:.6} prev_err={:.6} new_err={:.3e} ortho_pert={:.3e} r1_q={:.3e} r1_k={:.6}",
            r.target_cosine,
            r.prev_correct_read_cosine,
            r.prev_read_err_l2,
            r.new_acq_err_l2,
            r.unrelated_ortho_perturbation_l2,
            r.restored_1step_q_err_l2,
            r.restored_1step_k_err_l2
        );
    }
    println!(
        "AM-E exact_alias_budget_bytes = {}",
        suite.am_e.exact_alias_budget_bytes
    );
    for r in &suite.am_e.rows {
        println!(
            "  AM-E {:24} {:25} seen={:.4} unseen={:.4} false_tr={:.4} bytes={}",
            r.regime,
            r.comparator,
            r.seen_surface_acc,
            r.unseen_transfer_acc,
            r.unrelated_false_transfer_rate,
            r.ledger.total_bytes()
        );
    }
    for nc in &nc_records {
        println!("  {} [{}]: {}", nc.id, if nc.passed { "PASS" } else { "FAIL" }, nc.detail);
    }
    println!(
        "Wrote {} (sha256={}, {} bytes)",
        receipt_path.display(),
        sha256::digest_hex(receipt_str.as_bytes()),
        receipt_str.len()
    );
    println!(
        "Wrote {} (sha256={}, {} bytes)",
        inter_atlas_path.display(),
        sha256::digest_hex(inter_str.as_bytes()),
        inter_str.len()
    );
    println!(
        "Wrote {} (sha256={}, {} bytes)",
        ret_atlas_path.display(),
        sha256::digest_hex(ret_str.as_bytes()),
        ret_str.len()
    );
    println!(
        "Wrote {} (sha256={}, {} bytes)",
        trans_atlas_path.display(),
        sha256::digest_hex(trans_str.as_bytes()),
        trans_str.len()
    );
}
