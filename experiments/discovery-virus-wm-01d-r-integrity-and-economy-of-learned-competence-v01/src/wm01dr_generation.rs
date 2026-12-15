//! Standalone Binary Generation Format (`.wm01drgen`), Explicit Active vs Diagnostic Weight
//! Separation, Capability Descriptor, Lifecycle Manager, and Zero-Copy Arena Execution for `DV-WM-01D-R`.
//!
//! Guarantees:
//! - Strict separation of **Active Runtime Weights** (40-dim Consequence Vector + 20-dim Scalar L4 Gate
//!   + Integrity `AuthorityConfig` + Certified Stopping `PerturbationBoundConfig`) from **Diagnostic /
//!   Retired Weights** (unused L1/L2/L4-additive parent heads & non-active action models).
//! - Binary magic `WM1R`, format version `1`, SHA-256 integrity checksum, fail-closed load & swap,
//!   parent `DVRVGEN2` binding verification, and instant rollback support.
//! - Shared native execution path (`execute_wm01dr_native_prepared`) driving BOTH `OperationalDocument`
//!   evaluations and zero-copy `DemandScratchArena` benchmarks with zero per-doc heap churn.

use std::fs;
use std::path::{Path, PathBuf};

use crate::acquisition::{AcquisitionRule, OperationalCandidate, OperationalDocument};
use crate::corpus_synth::EntityClass;
use crate::demand_driven::{
    borrow_from_operational_doc, build_factorized_index_offline, evaluate_regime_zero_copy,
    finalize_causal_ledger_totals, finalize_single_decision, init_causal_interning_and_slabs,
    is_guaranteed_zero_delta_at2, lazy_retrieve_causal_streaming, lazy_retrieve_offline,
    write_candidate_causal_slabs, AttentionExpenditureLedger, BorrowedCandidate, CapPolicy,
    CompactRetrievedWitness, DemandConfig, DemandDocWorkspace, DemandError, DemandOrganization,
    DemandScratchArena, RawSpanCountsSource, RelationshipTier, StoppingConfig,
};
use crate::eligibility::{EligibilityConfig, SelectivePolicy};
use crate::exact_register::{ExecutionMode, RegisterComparator, RegisterConfig};
use crate::head_abi::ComposedCapsule;
use crate::integrity::{classify_span_geometry, SpanGeometryRelation};
use crate::json::Json;
use crate::kernel_m2::{stable_log_softmax_4, RecognitionDisposition};
use crate::lifecycle::{PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256};
use crate::regime::{
    ObservableRegimeClass, ObservableRegimeTelemetry, RegimeModulation, RegimePolicy,
};
use crate::sha256;
use crate::wm01d_features::{D_CAND_BASE, D_SIT_EVID};
use crate::wm01d_generation::LinearParamsF32;
use crate::wm01d_math::{sigmoid, StandardizedLinearModel};
use crate::wm01dr_r1_native::{
    build_offline_doc_feature_context, extract_cand_base_features_stack, NativeFeatureScratch,
};
use crate::wm01dr_r2_integrity::{AuthorityArm, AuthorityConfig};
use crate::wm01dr_r3_counterfactual::{
    CanonicalAction, ConsequenceSuite, ConsequenceVectorModel, StopReason, D_PRE_ACTION,
};

pub const WM01DRGEN_MAGIC: [u8; 4] = *b"WM1R";
pub const WM01DRGEN_FORMAT_VERSION: u32 = 1;
pub const WM01DR_SCHEMA_ID: &str = "wm01dr.pre40_sit20_conseq_ei5_cert/v1";

#[derive(Clone, Debug)]
pub struct ConsequenceParamsF32 {
    pub action_idx: u32,
    pub feature_dim: usize,
    pub r_model: LinearParamsF32,
    pub l_model: LinearParamsF32,
    pub a_model: LinearParamsF32,
    pub f_model: LinearParamsF32,
    pub u_model: LinearParamsF32,
    pub c_model: LinearParamsF32,
    pub cal_r_platt: [f32; 2],
    pub cal_l_platt: [f32; 2],
    pub cal_a_platt: [f32; 2],
    pub cal_f_platt: [f32; 2],
    pub has_cal: [bool; 4],
}

fn lin_from_std(m: &StandardizedLinearModel) -> LinearParamsF32 {
    LinearParamsF32 {
        mean: m.mean.iter().map(|&v| v as f32).collect(),
        inv_std: m.inv_std.iter().map(|&v| v as f32).collect(),
        weights: m.weights.iter().map(|&v| v as f32).collect(),
        bias: m.bias as f32,
    }
}

impl ConsequenceParamsF32 {
    pub fn from_model(m: &ConsequenceVectorModel) -> Self {
        let pack_platt = |p: Option<(f64, f64)>| -> ([f32; 2], bool) {
            match p {
                Some((a, b)) => ([a as f32, b as f32], true),
                None => ([1.0, 0.0], false),
            }
        };
        let (cr, hr) = pack_platt(m.cal_r_platt);
        let (cl, hl) = pack_platt(m.cal_l_platt);
        let (ca, ha) = pack_platt(m.cal_a_platt);
        let (cf, hf) = pack_platt(m.cal_f_platt);
        Self {
            action_idx: m.action.index() as u32,
            feature_dim: m.feature_dim,
            r_model: lin_from_std(&m.r_model),
            l_model: lin_from_std(&m.l_model),
            a_model: lin_from_std(&m.a_model),
            f_model: lin_from_std(&m.f_model),
            u_model: lin_from_std(&m.u_model),
            c_model: lin_from_std(&m.c_model),
            cal_r_platt: cr,
            cal_l_platt: cl,
            cal_a_platt: ca,
            cal_f_platt: cf,
            has_cal: [hr, hl, ha, hf],
        }
    }

    pub fn active_parameter_count(&self) -> usize {
        let lp_cnt = |lp: &LinearParamsF32| lp.weights.len() + 1;
        lp_cnt(&self.r_model)
            + lp_cnt(&self.l_model)
            + lp_cnt(&self.a_model)
            + lp_cnt(&self.f_model)
            + lp_cnt(&self.u_model)
            + lp_cnt(&self.c_model)
            + 8
    }

    #[inline]
    pub fn predict_u_cost(&self, x: &[f64], calibrated: bool, lambda_d: f64, mu: f64) -> f64 {
        let eval_prob = |lp: &LinearParamsF32, cal: [f32; 2], use_c: bool| -> f64 {
            let z = lp.logit_f64(x);
            if calibrated && use_c {
                sigmoid((cal[0] as f64) * z + (cal[1] as f64))
            } else {
                sigmoid(z)
            }
        };
        let r_hat = eval_prob(&self.r_model, self.cal_r_platt, self.has_cal[0]);
        let l_hat = eval_prob(&self.l_model, self.cal_l_platt, self.has_cal[1]);
        let a_hat = eval_prob(&self.a_model, self.cal_a_platt, self.has_cal[2]);
        let f_hat = eval_prob(&self.f_model, self.cal_f_platt, self.has_cal[3]);
        let c_hat = self.c_model.logit_f64(x).max(0.0);
        ((r_hat + f_hat) - lambda_d * (l_hat + a_hat)) - mu * c_hat
    }
}

#[derive(Clone, Debug)]
pub struct Wm01drActiveConfig {
    pub lambda_d: f64,
    pub mu: f64,
    pub use_calibrated_conseq: bool,
    pub use_two_step_scout: bool,
    pub use_certified_stop: bool,
    pub use_integrity_authority: bool,
    pub use_scalar_l4: bool,
    pub l4_logit_bound_cert: f64,
    pub l4_gate_floor: f64,
    // Integrity EI5 scalar thresholds
    pub auth_b_g: f64,
    pub auth_clip_b: f64,
    pub auth_tau_disagree_stop: f64,
    pub auth_gamma_disagree: f64,
    pub auth_tau_ig_ceil: f64,
    pub auth_single_group_damp: f64,
    pub auth_single_exact_floor: f64,
    pub auth_alpha_type: f64,
    pub auth_stem_cap_mult: f64,
}

impl Wm01drActiveConfig {
    pub fn from_calibrated(auth: &AuthorityConfig, mu: f64, l4_bound: f64) -> Self {
        Self {
            lambda_d: 2.0,
            mu,
            use_calibrated_conseq: true,
            use_two_step_scout: true,
            use_certified_stop: true,
            use_integrity_authority: true,
            use_scalar_l4: true,
            l4_logit_bound_cert: l4_bound,
            l4_gate_floor: 0.35,
            auth_b_g: auth.b_g,
            auth_clip_b: auth.clip_b,
            auth_tau_disagree_stop: auth.tau_disagree_stop,
            auth_gamma_disagree: auth.gamma_disagree,
            auth_tau_ig_ceil: auth.tau_ig_ceil,
            auth_single_group_damp: auth.single_group_damp,
            auth_single_exact_floor: auth.single_exact_floor,
            auth_alpha_type: auth.alpha_type,
            auth_stem_cap_mult: auth.stem_cap_mult,
        }
    }

    pub fn to_authority_config(&self, exec_mode: ExecutionMode) -> AuthorityConfig {
        AuthorityConfig {
            arm: if self.use_integrity_authority {
                AuthorityArm::Ei5FullAuthority
            } else {
                AuthorityArm::Ei0Unconstrained
            },
            exec_mode,
            use_l1_rel: false,
            use_l2_compat: false,
            use_l3_recruit: true,
            use_l4_scalar_gate: self.use_scalar_l4,
            b_g: self.auth_b_g,
            clip_b: self.auth_clip_b,
            tau_disagree_stop: self.auth_tau_disagree_stop,
            gamma_disagree: self.auth_gamma_disagree,
            tau_ig_ceil: self.auth_tau_ig_ceil,
            single_group_damp: self.auth_single_group_damp,
            single_exact_floor: self.auth_single_exact_floor,
            alpha_type: self.auth_alpha_type,
            enable_anti_monopoly_stem_cap: true,
            stem_cap_mult: self.auth_stem_cap_mult,
        }
    }
}

/// Complete Standalone `.wm01drgen` Generation Artifact.
#[derive(Clone, Debug)]
pub struct Wm01drLearnedGeneration {
    pub policy_id: String,
    pub parent_generation_id: String,
    pub parent_generation_sha256: String,
    pub wm01d_parent_sha256: String,
    pub schema_id: String,
    pub cfg: Wm01drActiveConfig,
    // ACTIVE RUNTIME WEIGHTS (exercised in production / R4 inference)
    pub active_conseq_a3_dd4: ConsequenceParamsF32,
    pub active_conseq_a6_scout: ConsequenceParamsF32,
    pub active_direct_l3: LinearParamsF32,
    pub active_gate_e_scalar: LinearParamsF32,
    // DIAGNOSTIC / RETAINED WEIGHTS (`active = false`; kept for reproduction/ablation only)
    pub diag_conseq_others: Vec<ConsequenceParamsF32>,
    pub diag_l4_class_heads: [LinearParamsF32; 4],
    pub payload_sha256: String,
}

impl Wm01drLearnedGeneration {
    pub fn build(
        policy_id: &str,
        wm01d_parent_sha256: &str,
        suite: &ConsequenceSuite,
        direct_l3: &StandardizedLinearModel,
        gate_e: &StandardizedLinearModel,
        l4_heads: &[StandardizedLinearModel; 4],
        cfg: Wm01drActiveConfig,
    ) -> Result<Self, String> {
        let a3 = suite
            .model_for(CanonicalAction::DrA3Dd4)
            .ok_or("missing DR-A3 consequence model")?;
        let a6 = suite
            .model_for(CanonicalAction::DrA6TwoStepScoutThenProbe)
            .ok_or("missing DR-A6 consequence model")?;
        let diag_others: Vec<ConsequenceParamsF32> = suite
            .per_action_models
            .iter()
            .filter(|m| {
                m.action != CanonicalAction::DrA3Dd4
                    && m.action != CanonicalAction::DrA6TwoStepScoutThenProbe
            })
            .map(ConsequenceParamsF32::from_model)
            .collect();

        let mut g = Self {
            policy_id: policy_id.to_string(),
            parent_generation_id: PINNED_DVRVGEN2_GENERATION_ID.to_string(),
            parent_generation_sha256: PINNED_DVRVGEN2_SHA256.to_string(),
            wm01d_parent_sha256: wm01d_parent_sha256.to_string(),
            schema_id: WM01DR_SCHEMA_ID.to_string(),
            cfg,
            active_conseq_a3_dd4: ConsequenceParamsF32::from_model(a3),
            active_conseq_a6_scout: ConsequenceParamsF32::from_model(a6),
            active_direct_l3: lin_from_std(direct_l3),
            active_gate_e_scalar: lin_from_std(gate_e),
            diag_conseq_others: diag_others,
            diag_l4_class_heads: [
                lin_from_std(&l4_heads[0]),
                lin_from_std(&l4_heads[1]),
                lin_from_std(&l4_heads[2]),
                lin_from_std(&l4_heads[3]),
            ],
            payload_sha256: String::new(),
        };
        let bytes = g.encode_bytes()?;
        let plen = u32::from_le_bytes(bytes[8..12].try_into().unwrap()) as usize;
        g.payload_sha256 = sha256::digest_hex(&bytes[12..12 + plen]);
        g.validate()?;
        Ok(g)
    }

    pub fn validate(&self) -> Result<(), String> {
        if self.parent_generation_id != PINNED_DVRVGEN2_GENERATION_ID
            || self.parent_generation_sha256 != PINNED_DVRVGEN2_SHA256
        {
            return Err("parent DVRVGEN2 binding mismatch".into());
        }
        if self.schema_id != WM01DR_SCHEMA_ID {
            return Err(format!("schema mismatch: {}", self.schema_id));
        }
        let chk_lin = |lp: &LinearParamsF32, d: usize, nm: &str| -> Result<(), String> {
            if lp.mean.len() != d || lp.inv_std.len() != d || lp.weights.len() != d {
                return Err(format!("{nm} dim mismatch: exp {d}"));
            }
            if !lp.bias.is_finite()
                || lp
                    .weights
                    .iter()
                    .chain(lp.mean.iter())
                    .chain(lp.inv_std.iter())
                    .any(|v| !v.is_finite())
            {
                return Err(format!("non-finite weight in {nm}"));
            }
            Ok(())
        };
        chk_lin(&self.active_conseq_a3_dd4.r_model, D_PRE_ACTION, "a3_r")?;
        chk_lin(&self.active_conseq_a6_scout.r_model, D_PRE_ACTION, "a6_r")?;
        chk_lin(&self.active_direct_l3, D_PRE_ACTION, "direct_l3")?;
        chk_lin(&self.active_gate_e_scalar, D_SIT_EVID, "gate_e")?;
        Ok(())
    }

    pub fn active_weights_bytes(&self) -> usize {
        // Active standardized linear storage: mean + inv_std + weights + bias in f32 (3*d + 1)*4
        let lin_bytes = |lp: &LinearParamsF32| (lp.weights.len() * 3 + 1) * 4;
        let conseq_bytes = |c: &ConsequenceParamsF32| {
            lin_bytes(&c.r_model)
                + lin_bytes(&c.l_model)
                + lin_bytes(&c.a_model)
                + lin_bytes(&c.f_model)
                + lin_bytes(&c.u_model)
                + lin_bytes(&c.c_model)
                + 8 * 4
                + 4
        };
        conseq_bytes(&self.active_conseq_a3_dd4)
            + conseq_bytes(&self.active_conseq_a6_scout)
            + lin_bytes(&self.active_direct_l3)
            + lin_bytes(&self.active_gate_e_scalar)
            + 18 * 8
    }

    pub fn diagnostic_weights_bytes(&self) -> usize {
        let lin_bytes = |lp: &LinearParamsF32| (lp.weights.len() * 3 + 1) * 4;
        let conseq_bytes = |c: &ConsequenceParamsF32| {
            lin_bytes(&c.r_model)
                + lin_bytes(&c.l_model)
                + lin_bytes(&c.a_model)
                + lin_bytes(&c.f_model)
                + lin_bytes(&c.u_model)
                + lin_bytes(&c.c_model)
                + 8 * 4
                + 4
        };
        self.diag_conseq_others.iter().map(conseq_bytes).sum::<usize>()
            + self.diag_l4_class_heads.iter().map(lin_bytes).sum::<usize>()
    }

    pub fn encode_bytes(&self) -> Result<Vec<u8>, String> {
        self.validate()?;
        let mut p = Vec::with_capacity(24 * 1024);
        let push_str = |buf: &mut Vec<u8>, s: &str| {
            buf.extend_from_slice(&(s.len() as u32).to_le_bytes());
            buf.extend_from_slice(s.as_bytes());
        };
        let push_lin = |buf: &mut Vec<u8>, lp: &LinearParamsF32| {
            buf.extend_from_slice(&(lp.weights.len() as u32).to_le_bytes());
            for &v in &lp.mean {
                buf.extend_from_slice(&v.to_le_bytes());
            }
            for &v in &lp.inv_std {
                buf.extend_from_slice(&v.to_le_bytes());
            }
            for &v in &lp.weights {
                buf.extend_from_slice(&v.to_le_bytes());
            }
            buf.extend_from_slice(&lp.bias.to_le_bytes());
        };
        let push_conseq = |buf: &mut Vec<u8>, c: &ConsequenceParamsF32| {
            buf.extend_from_slice(&c.action_idx.to_le_bytes());
            buf.extend_from_slice(&(c.feature_dim as u32).to_le_bytes());
            push_lin(buf, &c.r_model);
            push_lin(buf, &c.l_model);
            push_lin(buf, &c.a_model);
            push_lin(buf, &c.f_model);
            push_lin(buf, &c.u_model);
            push_lin(buf, &c.c_model);
            for &v in &c.cal_r_platt {
                buf.extend_from_slice(&v.to_le_bytes());
            }
            for &v in &c.cal_l_platt {
                buf.extend_from_slice(&v.to_le_bytes());
            }
            for &v in &c.cal_a_platt {
                buf.extend_from_slice(&v.to_le_bytes());
            }
            for &v in &c.cal_f_platt {
                buf.extend_from_slice(&v.to_le_bytes());
            }
            let mask = (c.has_cal[0] as u8)
                | ((c.has_cal[1] as u8) << 1)
                | ((c.has_cal[2] as u8) << 2)
                | ((c.has_cal[3] as u8) << 3);
            buf.push(mask);
        };

        push_str(&mut p, &self.policy_id);
        push_str(&mut p, &self.parent_generation_id);
        push_str(&mut p, &self.parent_generation_sha256);
        push_str(&mut p, &self.wm01d_parent_sha256);
        push_str(&mut p, &self.schema_id);

        let flags = (self.cfg.use_calibrated_conseq as u8)
            | ((self.cfg.use_two_step_scout as u8) << 1)
            | ((self.cfg.use_certified_stop as u8) << 2)
            | ((self.cfg.use_integrity_authority as u8) << 3)
            | ((self.cfg.use_scalar_l4 as u8) << 4);
        p.push(flags);
        for &v in &[
            self.cfg.lambda_d,
            self.cfg.mu,
            self.cfg.l4_logit_bound_cert,
            self.cfg.l4_gate_floor,
            self.cfg.auth_b_g,
            self.cfg.auth_clip_b,
            self.cfg.auth_tau_disagree_stop,
            self.cfg.auth_gamma_disagree,
            self.cfg.auth_tau_ig_ceil,
            self.cfg.auth_single_group_damp,
            self.cfg.auth_single_exact_floor,
            self.cfg.auth_alpha_type,
            self.cfg.auth_stem_cap_mult,
        ] {
            p.extend_from_slice(&v.to_le_bytes());
        }

        // Active runtime block
        push_conseq(&mut p, &self.active_conseq_a3_dd4);
        push_conseq(&mut p, &self.active_conseq_a6_scout);
        push_lin(&mut p, &self.active_direct_l3);
        push_lin(&mut p, &self.active_gate_e_scalar);

        // Diagnostic block (explicitly segregated)
        p.extend_from_slice(&(self.diag_conseq_others.len() as u32).to_le_bytes());
        for d in &self.diag_conseq_others {
            push_conseq(&mut p, d);
        }
        for h in &self.diag_l4_class_heads {
            push_lin(&mut p, h);
        }

        let csum = sha256::digest(&p);
        let mut out = Vec::with_capacity(12 + p.len() + 32);
        out.extend_from_slice(&WM01DRGEN_MAGIC);
        out.extend_from_slice(&WM01DRGEN_FORMAT_VERSION.to_le_bytes());
        out.extend_from_slice(&(p.len() as u32).to_le_bytes());
        out.extend_from_slice(&p);
        out.extend_from_slice(&csum);
        Ok(out)
    }

    pub fn decode_bytes(bytes: &[u8]) -> Result<Self, String> {
        if bytes.len() < 44 {
            return Err("truncated wm01drgen buffer".into());
        }
        if bytes[0..4] != WM01DRGEN_MAGIC {
            return Err("invalid WM1R magic".into());
        }
        let ver = u32::from_le_bytes(bytes[4..8].try_into().unwrap());
        if ver != WM01DRGEN_FORMAT_VERSION {
            return Err(format!("unsupported version {ver}"));
        }
        let plen = u32::from_le_bytes(bytes[8..12].try_into().unwrap()) as usize;
        if bytes.len() != 12 + plen + 32 {
            return Err(format!(
                "length mismatch: expected {}, got {}",
                12 + plen + 32,
                bytes.len()
            ));
        }
        let payload = &bytes[12..12 + plen];
        let got_csum = &bytes[12 + plen..];
        let exp_csum = sha256::digest(payload);
        if got_csum != exp_csum {
            return Err("ChecksumMismatch in wm01drgen payload".into());
        }
        let payload_sha256 = sha256::digest_hex(payload);

        let mut pos = 0usize;
        let read_u8 = |p: &mut usize| -> Result<u8, String> {
            if *p >= payload.len() {
                return Err("eof u8".into());
            }
            let v = payload[*p];
            *p += 1;
            Ok(v)
        };
        let read_u32 = |p: &mut usize| -> Result<u32, String> {
            if *p + 4 > payload.len() {
                return Err("eof u32".into());
            }
            let v = u32::from_le_bytes(payload[*p..*p + 4].try_into().unwrap());
            *p += 4;
            Ok(v)
        };
        let read_f32 = |p: &mut usize| -> Result<f32, String> {
            if *p + 4 > payload.len() {
                return Err("eof f32".into());
            }
            let v = f32::from_le_bytes(payload[*p..*p + 4].try_into().unwrap());
            *p += 4;
            Ok(v)
        };
        let read_f64 = |p: &mut usize| -> Result<f64, String> {
            if *p + 8 > payload.len() {
                return Err("eof f64".into());
            }
            let v = f64::from_le_bytes(payload[*p..*p + 8].try_into().unwrap());
            *p += 8;
            Ok(v)
        };
        let read_str = |p: &mut usize| -> Result<String, String> {
            let n = read_u32(p)? as usize;
            if *p + n > payload.len() {
                return Err("eof str".into());
            }
            let s = std::str::from_utf8(&payload[*p..*p + n])
                .map_err(|e| e.to_string())?
                .to_string();
            *p += n;
            Ok(s)
        };
        let read_lin = |p: &mut usize| -> Result<LinearParamsF32, String> {
            let d = read_u32(p)? as usize;
            let mut mean = Vec::with_capacity(d);
            let mut inv_std = Vec::with_capacity(d);
            let mut weights = Vec::with_capacity(d);
            for _ in 0..d {
                mean.push(read_f32(p)?);
            }
            for _ in 0..d {
                inv_std.push(read_f32(p)?);
            }
            for _ in 0..d {
                weights.push(read_f32(p)?);
            }
            let bias = read_f32(p)?;
            Ok(LinearParamsF32 {
                mean,
                inv_std,
                weights,
                bias,
            })
        };
        let read_conseq = |p: &mut usize| -> Result<ConsequenceParamsF32, String> {
            let action_idx = read_u32(p)?;
            let feature_dim = read_u32(p)? as usize;
            let r_model = read_lin(p)?;
            let l_model = read_lin(p)?;
            let a_model = read_lin(p)?;
            let f_model = read_lin(p)?;
            let u_model = read_lin(p)?;
            let c_model = read_lin(p)?;
            let cal_r_platt = [read_f32(p)?, read_f32(p)?];
            let cal_l_platt = [read_f32(p)?, read_f32(p)?];
            let cal_a_platt = [read_f32(p)?, read_f32(p)?];
            let cal_f_platt = [read_f32(p)?, read_f32(p)?];
            let mask = read_u8(p)?;
            Ok(ConsequenceParamsF32 {
                action_idx,
                feature_dim,
                r_model,
                l_model,
                a_model,
                f_model,
                u_model,
                c_model,
                cal_r_platt,
                cal_l_platt,
                cal_a_platt,
                cal_f_platt,
                has_cal: [
                    (mask & 1) != 0,
                    (mask & 2) != 0,
                    (mask & 4) != 0,
                    (mask & 8) != 0,
                ],
            })
        };

        let policy_id = read_str(&mut pos)?;
        let parent_generation_id = read_str(&mut pos)?;
        let parent_generation_sha256 = read_str(&mut pos)?;
        let wm01d_parent_sha256 = read_str(&mut pos)?;
        let schema_id = read_str(&mut pos)?;
        let flags = read_u8(&mut pos)?;
        let cfg = Wm01drActiveConfig {
            lambda_d: read_f64(&mut pos)?,
            mu: read_f64(&mut pos)?,
            l4_logit_bound_cert: read_f64(&mut pos)?,
            l4_gate_floor: read_f64(&mut pos)?,
            auth_b_g: read_f64(&mut pos)?,
            auth_clip_b: read_f64(&mut pos)?,
            auth_tau_disagree_stop: read_f64(&mut pos)?,
            auth_gamma_disagree: read_f64(&mut pos)?,
            auth_tau_ig_ceil: read_f64(&mut pos)?,
            auth_single_group_damp: read_f64(&mut pos)?,
            auth_single_exact_floor: read_f64(&mut pos)?,
            auth_alpha_type: read_f64(&mut pos)?,
            auth_stem_cap_mult: read_f64(&mut pos)?,
            use_calibrated_conseq: (flags & 1) != 0,
            use_two_step_scout: (flags & 2) != 0,
            use_certified_stop: (flags & 4) != 0,
            use_integrity_authority: (flags & 8) != 0,
            use_scalar_l4: (flags & 16) != 0,
        };

        let active_conseq_a3_dd4 = read_conseq(&mut pos)?;
        let active_conseq_a6_scout = read_conseq(&mut pos)?;
        let active_direct_l3 = read_lin(&mut pos)?;
        let active_gate_e_scalar = read_lin(&mut pos)?;

        let n_diag = read_u32(&mut pos)? as usize;
        let mut diag_conseq_others = Vec::with_capacity(n_diag);
        for _ in 0..n_diag {
            diag_conseq_others.push(read_conseq(&mut pos)?);
        }
        let diag_l4_class_heads = [
            read_lin(&mut pos)?,
            read_lin(&mut pos)?,
            read_lin(&mut pos)?,
            read_lin(&mut pos)?,
        ];

        if pos != payload.len() {
            return Err(format!("trailing bytes: {pos} != {}", payload.len()));
        }

        let g = Self {
            policy_id,
            parent_generation_id,
            parent_generation_sha256,
            wm01d_parent_sha256,
            schema_id,
            cfg,
            active_conseq_a3_dd4,
            active_conseq_a6_scout,
            active_direct_l3,
            active_gate_e_scalar,
            diag_conseq_others,
            diag_l4_class_heads,
            payload_sha256,
        };
        g.validate()?;
        Ok(g)
    }

    pub fn capability_descriptor_json(&self, file_sha256: &str, file_bytes: usize) -> Json {
        Json::obj()
            .put("descriptor_version", "wm01dr.capability.v1")
            .put("policy_id", self.policy_id.as_str())
            .put("schema_id", self.schema_id.as_str())
            .put("parent_generation_id", self.parent_generation_id.as_str())
            .put("parent_generation_sha256", self.parent_generation_sha256.as_str())
            .put("wm01d_parent_sha256", self.wm01d_parent_sha256.as_str())
            .put("file_sha256", file_sha256)
            .put("payload_sha256", self.payload_sha256.as_str())
            .put("serialized_bytes_total", file_bytes as u64)
            .put("active_runtime_weights_bytes", self.active_weights_bytes() as u64)
            .put("diagnostic_non_active_weights_bytes", self.diagnostic_weights_bytes() as u64)
            .put("authority_class", "PROPOSED_RESEARCH_HOLD_QUALIFICATION")
            .put("contracted_surfaces", Json::Arr(vec![
                Json::Str("STOP_CERTIFIED (exact worst-case margin certificate)".into()),
                Json::Str("DR-A0/DR-A3/DR-A6 Calibrated Consequence Vector selector (D_PRE_ACTION=40)".into()),
                Json::Str("EI5 Bounded Intervention Authority (dedup + b_g/clip_b + disagree + LOO I_g)".into()),
                Json::Str("Scalar L4 Gate E (D_SIT_EVID=20)".into()),
                Json::Str("Zero-Copy DemandScratchArena Native Pipeline + Causal Pass-1 Continuation".into()),
            ]))
            .put("disabled_or_retired_surfaces", Json::Arr(vec![
                Json::Str("L1 Reliability Filter (diag_only, inactive)".into()),
                Json::Str("L2 Compatibility Ranker (diag_only, inactive)".into()),
                Json::Str("Full Additive L4 + LowRank UV^T (diag_only, inactive)".into()),
            ]))
    }
}

/// Lifecycle manager supporting locate, checksum validation, atomic research bind, and parent rollback.
#[derive(Clone, Debug, Default)]
pub struct Wm01drGenerationManager {
    pub staged_path: Option<PathBuf>,
    pub active: Option<Wm01drLearnedGeneration>,
    pub previous_backup: Option<Wm01drLearnedGeneration>,
    pub rolled_back_to_parent: bool,
    pub disabled_overlay: bool,
}

impl Wm01drGenerationManager {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn load_and_verify(&mut self, path: &Path) -> Result<Wm01drLearnedGeneration, String> {
        let bytes = fs::read(path).map_err(|e| format!("read wm01drgen {}: {e}", path.display()))?;
        let gen = Wm01drLearnedGeneration::decode_bytes(&bytes)?;
        self.staged_path = Some(path.to_path_buf());
        Ok(gen)
    }

    pub fn bind_active(
        &mut self,
        gen: Wm01drLearnedGeneration,
        disabled: bool,
    ) -> Result<(), String> {
        gen.validate()?;
        if let Some(cur) = self.active.take() {
            self.previous_backup = Some(cur);
        }
        self.active = Some(gen);
        self.disabled_overlay = disabled;
        self.rolled_back_to_parent = false;
        Ok(())
    }

    pub fn rollback(&mut self) -> Result<(), String> {
        if let Some(prev) = self.previous_backup.take() {
            self.active = Some(prev);
        } else {
            self.active = None;
            self.rolled_back_to_parent = true;
        }
        Ok(())
    }
}

// ============================================================================
// Zero-Copy Integrated Execution Engine (`NR` + `STOP_CERTIFIED` + Conseq + `EI5` + Scalar L4)
// ============================================================================

#[inline]
fn cert_stop_zero_alloc(
    cand: &BorrowedCandidate,
    _all_cands: &[BorrowedCandidate],
    cap: &ComposedCapsule,
    regime: &RegimeModulation,
    clip_b: f64,
) -> bool {
    if !cand.admitted_post_bc1() {
        return true;
    }
    if matches!(cand.frozen_disposition, RecognitionDisposition::EntityOutOfOntology)
        || (cap.cfg.use_u4 && cand.u < cap.tau_u)
    {
        return true;
    }
    let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    if is_guaranteed_zero_delta_at2(cand, &sel_cfg, regime) {
        return true;
    }
    let bound = clip_b.min(sel_cfg.alpha_type * 1.15 * regime.gain_scale);
    let best_idx = cand.best_type.index().min(3);
    let mut worst_z = [0.0f64; 4];
    for k in 0..4 {
        if k == best_idx {
            worst_z[k] = cand.z_t[k] - bound;
        } else {
            worst_z[k] = cand.z_t[k] + bound;
        }
    }
    let (wp, _) = stable_log_softmax_4(worst_z).unwrap_or(([0.25; 4], [-1.386; 4]));
    let w_best = (0..4)
        .max_by(|&a, &b| wp[a].total_cmp(&wp[b]))
        .unwrap_or(0);
    w_best == best_idx
        && wp[w_best] >= cap.tau_defer
        && cand.frozen_disposition == RecognitionDisposition::EntityTyped(cand.best_type)
}

#[derive(Clone, Copy)]
struct StackGroup {
    class_weights: [f64; 4],
    ooo_weight: f64,
    total_weight: f64,
    max_cw: f64,
    has_exact_or_alias: bool,
    has_aq01: bool,
    has_aq26: bool,
    rep_idx: usize,
}

#[inline]
fn fnv_lower_trim(s: &str) -> u64 {
    let mut h = 0xcbf2_9ce4_8422_2325u64;
    for &b in s.trim().as_bytes() {
        h ^= b.to_ascii_lowercase() as u64;
        h = h.wrapping_mul(0x1000_0000_01b3);
    }
    h
}

/// Zero-alloc `EI5` bounded authority delta on `arena.retrieved` slices (`<= 64` retrieved witnesses).
fn compute_zero_alloc_ei5_delta(
    text: &str,
    target: &BorrowedCandidate,
    retrieved: &[CompactRetrievedWitness],
    telemetry: &ObservableRegimeTelemetry,
    regime: &RegimeModulation,
    cfg: &Wm01drActiveConfig,
    gen: &Wm01drLearnedGeneration,
    sel_cfg: &EligibilityConfig,
) -> (f64, [f64; 4], bool, bool, u16) {
    // Returns (g_entity, delta_z_t, auth_veto, used_zero_evid, used_count)
    if retrieved.is_empty()
        || !target.admitted_post_bc1()
        || matches!(target.frozen_disposition, RecognitionDisposition::EntityOutOfOntology)
    {
        return (0.0, [0.0; 4], false, true, 0);
    }

    // Copy valid finite witnesses onto fixed stack buffer (capped at 48 >= k_read=4)
    let mut valid_idx = [0usize; 48];
    let mut vlen = 0usize;
    for (i, rw) in retrieved.iter().enumerate() {
        if rw.cand_idx == target.cand_idx {
            continue;
        }
        if !(rw.reliability_cw.is_finite()
            && rw.rel_strength_rtw.is_finite()
            && rw.recency_weight.is_finite())
        {
            continue;
        }
        if rw.reliability_cw <= 0.0 || rw.rel_strength_rtw <= 0.0 || rw.recency_weight <= 0.0 {
            continue;
        }
        if rw.start_byte < target.end_byte && target.start_byte < rw.end_byte {
            continue;
        }
        if vlen < 48 {
            valid_idx[vlen] = i;
            vlen += 1;
        }
    }
    if vlen == 0 {
        return (0.0, [0.0; 4], false, true, 0);
    }

    // Insertion-sort valid_idx by deterministic priority (strength descending, byte order)
    for i in 1..vlen {
        let mut j = i;
        while j > 0 {
            let a = &retrieved[valid_idx[j - 1]];
            let b = &retrieved[valid_idx[j]];
            let wa = a.reliability_cw * a.rel_strength_rtw * a.recency_weight;
            let wb = b.reliability_cw * b.rel_strength_rtw * b.recency_weight;
            if wb > wa || (wb == wa && b.start_byte < a.start_byte) {
                valid_idx.swap(j - 1, j);
                j -= 1;
            } else {
                break;
            }
        }
    }

    // Cluster by overlapping physical span or identical lowercase surface in stack
    let mut cluster_id = [0usize; 48];
    for i in 0..vlen {
        cluster_id[i] = i;
    }
    let mut stem_hashes = [0u64; 48];
    for i in 0..vlen {
        let rw = &retrieved[valid_idx[i]];
        let surf = text.get(rw.start_byte as usize..rw.end_byte as usize).unwrap_or("");
        stem_hashes[i] = fnv_lower_trim(surf);
    }
    for i in 0..vlen {
        let rwi = &retrieved[valid_idx[i]];
        let si = (rwi.start_byte, rwi.end_byte);
        for j in (i + 1)..vlen {
            let rwj = &retrieved[valid_idx[j]];
            let sj = (rwj.start_byte, rwj.end_byte);
            let same_locus = match classify_span_geometry(si, sj) {
                SpanGeometryRelation::IdenticalSpan | SpanGeometryRelation::PartialCrossingOverlap => true,
                SpanGeometryRelation::StrictContainment { .. } => stem_hashes[i] == stem_hashes[j],
                SpanGeometryRelation::Disjoint => {
                    rwj.sentence_distance == rwi.sentence_distance && stem_hashes[i] == stem_hashes[j]
                }
            };
            if same_locus {
                let old_c = cluster_id[j];
                let new_c = cluster_id[i];
                for x in 0..vlen {
                    if cluster_id[x] == old_c {
                        cluster_id[x] = new_c;
                    }
                }
            }
        }
    }

    // Build deduplicated provenance groups on stack
    let mut groups = [StackGroup {
        class_weights: [0.0; 4],
        ooo_weight: 0.0,
        total_weight: 0.0,
        max_cw: 0.0,
        has_exact_or_alias: false,
        has_aq01: false,
        has_aq26: false,
        rep_idx: 0,
    }; 48];
    let mut glen = 0usize;
    let mut seen_cluster = [false; 48];
    for i in 0..vlen {
        let cid = cluster_id[i];
        if seen_cluster[cid] {
            continue;
        }
        seen_cluster[cid] = true;
        // Deduplicate discrete disposition class per group using best representative per class
        let mut best_for_cls = [None::<usize>; 5]; // 0..3 EntityTyped, 4 OOO
        let mut rep_first = i;
        let mut first_set = false;
        for j in 0..vlen {
            if cluster_id[j] != cid {
                continue;
            }
            if !first_set {
                rep_first = j;
                first_set = true;
            }
            let rw = &retrieved[valid_idx[j]];
            match rw.frozen_disposition {
                RecognitionDisposition::EntityTyped(cls) if cls.index() < 4 => {
                    if best_for_cls[cls.index()].is_none() {
                        best_for_cls[cls.index()] = Some(j);
                    }
                }
                RecognitionDisposition::EntityOutOfOntology => {
                    if best_for_cls[4].is_none() {
                        best_for_cls[4] = Some(j);
                    }
                }
                _ => {}
            }
        }

        let mut g = StackGroup {
            class_weights: [0.0; 4],
            ooo_weight: 0.0,
            total_weight: 0.0,
            max_cw: 0.0,
            has_exact_or_alias: false,
            has_aq01: false,
            has_aq26: false,
            rep_idx: valid_idx[rep_first],
        };
        let mut max_raw = 0.0f64;
        for slot in 0..5 {
            if let Some(j) = best_for_cls[slot] {
                let rw = &retrieved[valid_idx[j]];
                let cw = rw.reliability_cw.clamp(0.0, 1.0);
                let rtw = (rw.rel_strength_rtw * rw.recency_weight).clamp(0.0, 1.0);
                let w = cw * rtw;
                g.max_cw = g.max_cw.max(cw);
                max_raw = max_raw.max(w);
                if matches!(rw.rel_rule, AcquisitionRule::Aq0ExactSurface | AcquisitionRule::Aq1CaseNormalized) {
                    g.has_exact_or_alias = true;
                    g.has_aq01 = true;
                } else if matches!(rw.rel_rule, AcquisitionRule::Aq2ExplicitAlias) {
                    g.has_exact_or_alias = true;
                    g.has_aq26 = true;
                } else {
                    g.has_aq26 = true;
                }
                if slot < 4 {
                    g.class_weights[slot] += w;
                } else {
                    g.ooo_weight += w;
                }
            }
        }
        let raw_sum: f64 = g.class_weights.iter().sum::<f64>() + g.ooo_weight;
        if raw_sum > max_raw && raw_sum > 1e-12 {
            let s = max_raw / raw_sum;
            for v in &mut g.class_weights {
                *v *= s;
            }
            g.ooo_weight *= s;
        }
        g.total_weight = g.class_weights.iter().sum::<f64>() + g.ooo_weight;
        if g.total_weight > 0.0 && glen < 48 {
            groups[glen] = g;
            glen += 1;
        }
    }
    if glen == 0 {
        return (0.0, [0.0; 4], false, true, 0);
    }

    // Evaluate bounded subset helper over groups (mirrors `wm01dr_r2_integrity::eval_group_subset_delta` verbatim)
    let eval_subset = |skip_idx: Option<usize>| -> (f64, [f64; 4], f64) {
        if !target.admitted_post_bc1()
            || target.frozen_disposition == RecognitionDisposition::EntityOutOfOntology
        {
            return (0.0, [0.0; 4], 0.0);
        }
        let mut class_support = [0.0f64; 4];
        let mut class_counts = [0usize; 4];
        let mut class_max_cw = [0.0f64; 4];
        let mut class_has_exact = [false; 4];
        let mut ooo_sup = 0.0f64;
        let mut max_cw = 0.0f64;
        let mut cnt = 0usize;
        let mut has_aq7 = false;
        for gi in 0..glen {
            if skip_idx == Some(gi) {
                continue;
            }
            cnt += 1;
            let g = &groups[gi];
            max_cw = max_cw.max(g.max_cw);
            ooo_sup += g.ooo_weight;
            if retrieved[g.rep_idx].rel_rule == AcquisitionRule::Aq7CompetingContradictory {
                has_aq7 = true;
            }
            for k in 0..4 {
                if g.class_weights[k] > 0.0 {
                    class_support[k] += g.class_weights[k];
                    class_counts[k] += 1;
                    class_max_cw[k] = class_max_cw[k].max(g.max_cw);
                    if g.has_exact_or_alias {
                        class_has_exact[k] = true;
                    }
                }
            }
        }
        if cnt == 0 {
            return (0.0, [0.0; 4], 0.0);
        }
        let mut best_k = 0usize;
        let mut second_k = 1usize;
        if class_support[1] > class_support[0] {
            best_k = 1;
            second_k = 0;
        }
        for k in 2..4 {
            if class_support[k] > class_support[best_k] {
                second_k = best_k;
                best_k = k;
            } else if class_support[k] > class_support[second_k] {
                second_k = k;
            }
        }
        let best_sup = class_support[best_k];
        let second_sup = class_support[second_k];
        let total_sup = class_support.iter().sum::<f64>() + ooo_sup;
        if best_sup <= 1e-12 || total_sup <= 1e-12 {
            return (0.0, [0.0; 4], max_cw);
        }
        let best_share = best_sup / total_sup;
        let has_local_conflict = (second_sup > 0.0 && second_sup >= sel_cfg.conflict_ratio * best_sup)
            || (ooo_sup >= sel_cfg.conflict_ratio * best_sup)
            || (has_aq7 && second_sup > 0.0);
        if has_local_conflict {
            return (0.0, [0.0; 4], max_cw);
        }

        let corroboration_ok = if regime.require_strict_corroboration {
            class_counts[best_k] >= 2
                || (class_has_exact[best_k] && class_max_cw[best_k] >= sel_cfg.single_reliable_floor)
        } else {
            class_counts[best_k] >= 2
                || (class_has_exact[best_k] && class_max_cw[best_k] >= 0.58)
                || (best_sup >= sel_cfg.theta_strong)
        };
        if !corroboration_ok {
            return (0.0, [0.0; 4], max_cw);
        }

        let is_deferred = target.frozen_disposition == RecognitionDisposition::EntityTypeUnknown;
        let is_frozen_typed = matches!(target.frozen_disposition, RecognitionDisposition::EntityTyped(_));
        let is_frozen_confident = is_frozen_typed
            && (target.best_type_prob >= (sel_cfg.preserve_tp_floor + regime.preserve_floor_shift)
                || target.type_margin() >= sel_cfg.preserve_margin_floor);
        if is_frozen_confident {
            return (0.0, [0.0; 4], max_cw);
        }

        let best_cls = EntityClass::from_index(best_k);
        let mean_cw = class_support[best_k] / class_counts[best_k].max(1) as f64;
        let need = if is_deferred {
            1.0
        } else if target.best_type != best_cls {
            (1.0 - target.best_type_prob * 0.65).clamp(0.35, 1.0)
        } else {
            0.5
        };
        let multi_boost = (1.0 + 0.15 * (class_counts[best_k].saturating_sub(1) as f64)).min(1.35);
        let g_sp7 = (mean_cw * best_share * need * multi_boost * regime.gain_scale).clamp(0.0, 1.0);
        if g_sp7 <= 1e-12 {
            return (0.0, [0.0; 4], max_cw);
        }

        let mut dz = [0.0f64; 4];
        let denom = total_sup.max(1.0);
        for gi in 0..glen {
            if skip_idx == Some(gi) {
                continue;
            }
            let g = &groups[gi];
            if g.total_weight <= 1e-12 {
                continue;
            }
            let mut g_dz = [0.0f64; 4];
            let scale_g = cfg.auth_alpha_type
                * need
                * regime.gain_scale
                * multi_boost
                * (g.total_weight / denom);
            for k in 0..4 {
                let p_gk = g.class_weights[k] / g.total_weight;
                g_dz[k] = scale_g * (p_gk - 0.25);
            }
            let ng = g_dz.iter().fold(0.0f64, |acc, v| acc.max(v.abs()));
            if ng > cfg.auth_b_g && ng > 1e-12 {
                let c = cfg.auth_b_g / ng;
                for v in &mut g_dz {
                    *v *= c;
                }
            }
            for k in 0..4 {
                dz[k] += g_dz[k];
            }
        }
        let max_abs = dz.iter().fold(0.0f64, |acc, v| acc.max(v.abs()));
        if max_abs > cfg.auth_clip_b && max_abs > 1e-12 {
            let s = cfg.auth_clip_b / max_abs;
            for v in &mut dz {
                *v *= s;
            }
        }
        (g_sp7, dz, max_cw)
    };

    let (mut g_full, mut dz_full, max_cw_full) = eval_subset(None);
    if !cfg.use_integrity_authority {
        return (g_full, dz_full, false, false, glen as u16);
    }

    // EI3: Observable Multi-View Disagreement
    let mut class_sup = [0.0f64; 4];
    let mut aq01_sup = [0.0f64; 4];
    let mut aq26_sup = [0.0f64; 4];
    for gi in 0..glen {
        let g = &groups[gi];
        for k in 0..4 {
            class_sup[k] += g.class_weights[k];
            if g.has_aq01 {
                aq01_sup[k] += g.class_weights[k];
            }
            if g.has_aq26 {
                aq26_sup[k] += g.class_weights[k];
            }
        }
    }
    let wsum: f64 = class_sup.iter().sum();
    let mut ent = 0.0f64;
    if wsum > 1e-12 {
        for &w in &class_sup {
            if w > 1e-12 {
                let p = w / wsum;
                ent -= p * p.ln();
            }
        }
        ent /= 4.0f64.ln();
    }
    let t_best = target.best_type.index().min(3);
    let w_best = (0..4)
        .max_by(|&a, &b| class_sup[a].total_cmp(&class_sup[b]))
        .unwrap_or(0);
    let w_top_share = if wsum > 1e-12 { class_sup[w_best] / wsum } else { 0.0 };
    let target_agree = if wsum > 1e-12 { class_sup[t_best] / wsum } else { 0.0 };
    let t_w_disagree = if w_best != t_best {
        (target.best_type_prob * (1.0 - target_agree)).clamp(0.0, 1.0)
    } else {
        0.0
    };
    let s01: f64 = aq01_sup.iter().sum();
    let s26: f64 = aq26_sup.iter().sum();
    let rule_disagree = if s01 > 1e-12 && s26 > 1e-12 {
        let b01 = (0..4).max_by(|&a, &b| aq01_sup[a].total_cmp(&aq01_sup[b])).unwrap_or(0);
        let b26 = (0..4).max_by(|&a, &b| aq26_sup[a].total_cmp(&aq26_sup[b])).unwrap_or(0);
        if b01 != b26 { 0.45 } else { 0.0 }
    } else {
        0.0
    };
    let delta_disagree =
        (0.45 * ent + 0.30 * (1.0 - w_top_share) + 0.15 * t_w_disagree + rule_disagree)
            .clamp(0.0, 1.0);

    // EI4: Leave-One-Group-Out Stability `I_g`
    let mut ig_max = 0.0f64;
    for gi in 0..glen {
        let (_, dz_sub, _) = eval_subset(Some(gi));
        for k in 0..4 {
            ig_max = ig_max.max((dz_full[k] - dz_sub[k]).abs());
        }
    }

    let mut auth_veto = false;
    if delta_disagree >= cfg.auth_tau_disagree_stop {
        g_full = 0.0;
        dz_full = [0.0; 4];
        auth_veto = true;
    } else {
        let mut scale = (1.0 - cfg.auth_gamma_disagree * delta_disagree).clamp(0.0, 1.0);
        if ig_max > cfg.auth_tau_ig_ceil && glen <= 2 {
            scale *= cfg.auth_single_group_damp;
        }
        g_full *= scale;
        for v in &mut dz_full {
            *v *= scale;
        }
    }

    // Scalar L4 Gate (`gate_e_scalar` on stack `D_SIT_EVID=20`)
    if cfg.use_scalar_l4
        && !auth_veto
        && g_full > 0.0
        && matches!(
            target.frozen_disposition,
            RecognitionDisposition::EntityTyped(_) | RecognitionDisposition::EntityTypeUnknown
        )
    {
        let mut exact_cnt = 0.0f64;
        let mut alias_cnt = 0.0f64;
        let mut aq7_cnt = 0.0f64;
        let mut sum_cw = 0.0f64;
        let mut min_sd = f64::MAX;
        let mut max_sd = 0.0f64;
        let mut class_mass = [0.0f64; 4];
        for gi in 0..glen {
            let rw = &retrieved[groups[gi].rep_idx];
            match rw.rel_rule {
                AcquisitionRule::Aq0ExactSurface | AcquisitionRule::Aq1CaseNormalized => exact_cnt += 1.0,
                AcquisitionRule::Aq2ExplicitAlias
                | AcquisitionRule::Aq3IntroDefinition
                | AcquisitionRule::Aq5SuperEntityRelation
                | AcquisitionRule::Aq6RepeatedContextualCompat => alias_cnt += 1.0,
                AcquisitionRule::Aq7CompetingContradictory
                | AcquisitionRule::Aq4StructuralContainment => aq7_cnt += 1.0,
            }
            sum_cw += rw.reliability_cw;
            let sd = rw.sentence_distance as f64;
            min_sd = min_sd.min(sd);
            max_sd = max_sd.max(sd);
            if let RecognitionDisposition::EntityTyped(cls) = rw.frozen_disposition {
                if cls.index() < 4 {
                    class_mass[cls.index()] += rw.reliability_cw * rw.recency_weight;
                }
            }
        }
        let tot_w = glen as f64;
        let mut sorted_m = class_mass;
        sorted_m.sort_by(|a, b| b.total_cmp(a));
        let sum_m: f64 = class_mass.iter().sum();
        let mut w_ent = 0.0f64;
        if sum_m > 1e-12 {
            for &m in &class_mass {
                if m > 1e-12 {
                    let p = m / sum_m;
                    w_ent -= p * p.ln();
                }
            }
            w_ent /= 4.0f64.ln();
        }
        let best_i = target.best_type.index().min(3);
        let agree = class_mass[best_i];
        let contradict = (sum_m - agree).max(0.0);
        let mut sit = [0.0f64; D_SIT_EVID];
        sit[0] = (exact_cnt / 8.0).min(1.0);
        sit[1] = (alias_cnt / 8.0).min(1.0);
        sit[2] = (aq7_cnt / 8.0).min(1.0);
        sit[3] = max_cw_full;
        sit[4] = sum_cw / tot_w;
        sit[5] = w_ent;
        sit[6] = 0.5;
        sit[7] = (0.5 * tot_w / 4.0).min(1.0);
        sit[8] = (tot_w / 8.0).min(1.0);
        sit[9] = (agree / 4.0).min(1.0);
        sit[10] = (contradict / 4.0).min(1.0);
        sit[11] = ((sorted_m[0] - sorted_m[1]) / 4.0).clamp(0.0, 1.0);
        sit[12] = if min_sd < 1e6 { (min_sd / 30.0).min(1.0) } else { 1.0 };
        sit[13] = (max_sd / 60.0).min(1.0);
        sit[14] = if class_mass[best_i] > 0.0 { 1.0 } else { 0.0 };
        sit[15] = 0.0;
        sit[16] = g_full.clamp(0.0, 1.0);
        sit[17] = dz_full[best_i].clamp(-3.0, 3.0);
        sit[18] = telemetry.pass1_ooo_fraction;
        sit[19] = regime.gain_scale;

        let ge = sigmoid(gen.active_gate_e_scalar.logit_f64(&sit)).clamp(0.0, 1.0);
        g_full = ge;
        for v in &mut dz_full {
            *v *= ge;
        }
    }

    (g_full, dz_full, auth_veto, false, glen as u16)
}

#[derive(Clone, Debug, Default)]
pub struct Wm01drNativeLedger {
    pub demand: AttentionExpenditureLedger,
    pub scratch: NativeFeatureScratch,
    pub lower_counts: Vec<u32>,
    pub lower_counts_prior: Vec<u32>,
    pub has_super: Vec<bool>,
    pub has_sub: Vec<bool>,
    pub nest_depth: Vec<u16>,
    pub obs_ooo_before: Vec<f64>,
    pub obs_rep_before: Vec<f64>,
    pub stop_counts: [u64; 5],
    pub postings_retained: u64,
    pub docs_processed: u64,
    pub peak_scratch_bytes: usize,
}

impl Wm01drNativeLedger {
    pub fn reset(&mut self) {
        self.demand.reset();
        self.scratch.clear();
        self.lower_counts.clear();
        self.lower_counts_prior.clear();
        self.has_super.clear();
        self.has_sub.clear();
        self.nest_depth.clear();
        self.obs_ooo_before.clear();
        self.obs_rep_before.clear();
        self.stop_counts = [0; 5];
        self.postings_retained = 0;
        self.docs_processed = 0;
        self.peak_scratch_bytes = 0;
    }

    pub fn allocated_bytes(&self) -> usize {
        self.demand.peak_arena_bytes
            + self.scratch.allocated_bytes()
            + self.lower_counts.capacity() * 4
            + self.lower_counts_prior.capacity() * 4
            + self.has_super.capacity()
            + self.has_sub.capacity()
            + self.nest_depth.capacity() * 2
            + self.obs_ooo_before.capacity() * 8
            + self.obs_rep_before.capacity() * 8
    }
}

/// Integrated Zero-Copy Native Arena Execution for `Wm01drLearnedGeneration`.
/// Drives BOTH offline & causal modes directly on `DemandScratchArena` + `DemandDocWorkspace`.
pub fn execute_wm01dr_native_prepared(
    ws: &DemandDocWorkspace<'_>,
    op_cands: Option<&[OperationalCandidate]>,
    cap: &ComposedCapsule,
    gen: &Wm01drLearnedGeneration,
    exec_mode: ExecutionMode,
    mask_zero_evidence: bool,
    disabled_base: bool,
    arena: &mut DemandScratchArena,
    ledger: &mut Wm01drNativeLedger,
) -> Result<RegimeModulation, DemandError> {
    let m = arena.candidates.len();
    arena.decisions.clear();
    arena.decisions.reserve(m);
    ledger.docs_processed += 1;

    if disabled_base || mask_zero_evidence {
        for i in 0..m {
            let t = arena.candidates[i];
            arena.decisions.push(finalize_single_decision(
                &t,
                0.0,
                [0.0; 4],
                false,
                0,
                0,
                cap,
                true,
            ));
        }
        return Ok(RegimeModulation::default());
    }

    let mut reg_cfg = RegisterConfig::for_comparator(RegisterComparator::Dr7BoundedMultiWitness, exec_mode);
    reg_cfg.acq_cfg = RelationshipTier::AqR2ExactAliasContradiction.acq_config();
    let dcfg = DemandConfig {
        org: DemandOrganization::Dd4NarrowAq0Aq2Aq7,
        tier: RelationshipTier::AqR2ExactAliasContradiction,
        cap_policy: CapPolicy::BoundedCap1,
        reg_cfg,
        sel_cfg: EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
        regime_policy: RegimePolicy::Rg3ContinuousRegimeModulated,
        stopping: StoppingConfig::BOTH_EXACT,
        enable_direct_bucket_fallback: true,
    };

    let causal_only = exec_mode == ExecutionMode::CausalPrefixOnly;
    let off_regime = if causal_only {
        init_causal_interning_and_slabs(ws, &dcfg, RawSpanCountsSource::None, arena, &mut ledger.demand)?
    } else {
        build_factorized_index_offline(ws, &dcfg, RawSpanCountsSource::None, arena, &mut ledger.demand)?;
        evaluate_regime_zero_copy(RegimePolicy::Rg3ContinuousRegimeModulated, ws, arena).1
    };
    let mut off_tel = ObservableRegimeTelemetry::default();
    if !causal_only {
        off_tel = evaluate_regime_zero_copy(RegimePolicy::Rg3ContinuousRegimeModulated, ws, arena).0;
    }

    // Zero-alloc precomputation of lower counts, prefix stats, and span nesting using shared R1 helper
    if !causal_only {
        build_offline_doc_feature_context(arena, &mut ledger.scratch);
    }
    let n_keys = arena.lower_interner.len().max(1);
    ledger.lower_counts.clear();
    ledger.lower_counts.resize(n_keys, 0);
    ledger.lower_counts_prior.clear();
    ledger.lower_counts_prior.resize(m, 0);
    ledger.obs_ooo_before.clear();
    ledger.obs_ooo_before.resize(m, 0.0);
    ledger.obs_rep_before.clear();
    ledger.obs_rep_before.resize(m, 0.0);

    let mut adm_cnt = 0usize;
    let mut ooo_cnt = 0usize;
    let mut rep_cnt = 0usize;
    for i in 0..m {
        let t = arena.candidates[i];
        if t.admitted_post_bc1() {
            let lid = t.lower_surf_id as usize;
            if lid < n_keys {
                ledger.lower_counts_prior[i] = ledger.lower_counts[lid];
                if ledger.lower_counts[lid] > 0 {
                    rep_cnt += 1;
                }
                ledger.lower_counts[lid] += 1;
            }
            if matches!(t.frozen_disposition, RecognitionDisposition::EntityOutOfOntology) {
                ooo_cnt += 1;
            }
            adm_cnt += 1;
        }
        if adm_cnt > 0 {
            ledger.obs_ooo_before[i] = ooo_cnt as f64 / adm_cnt as f64;
            ledger.obs_rep_before[i] = rep_cnt as f64 / adm_cnt as f64;
        }
    }
    if !causal_only {
        let doc_ooo = if adm_cnt > 0 { ooo_cnt as f64 / adm_cnt as f64 } else { 0.0 };
        let doc_rep = if adm_cnt > 0 { rep_cnt as f64 / adm_cnt as f64 } else { 0.0 };
        ledger.obs_ooo_before.fill(doc_ooo);
        ledger.obs_rep_before.fill(doc_rep);
    }
    let adm_density = adm_cnt as f64 / ws.tokens.len().max(1) as f64;
    let doc_def_fr = off_tel.pass1_deferred_fraction;
    let doc_mq = off_tel.pass1_mean_q_admitted;
    let sent_cnt = ws.sentence_spans.len().max(1) as f64;

    // Scout config for DR-A6
    let mut scout_dcfg = dcfg;
    scout_dcfg.reg_cfg.acq_cfg = crate::acquisition::AcquisitionConfig::AQ0_ONLY;
    scout_dcfg.enable_direct_bucket_fallback = false;

    let mut sup_prefix = 0usize;
    for i in 0..m {
        let target = arena.candidates[i];
        if !target.admitted_post_bc1() {
            arena.decisions.push(finalize_single_decision(
                &target,
                0.0,
                [0.0; 4],
                false,
                0,
                0,
                cap,
                true,
            ));
            continue;
        }
        let (has_super_i, has_sub_i, nest_depth_i) = if !causal_only {
            (
                ledger.scratch.has_super_adm[i],
                ledger.scratch.has_sub_adm[i],
                ledger.scratch.nesting_depth_adm[i],
            )
        } else {
            let mut hsup = false;
            let mut hsub = false;
            let mut nd: u16 = 0;
            for j in 0..i {
                let pj = &arena.candidates[j];
                if !pj.admitted_post_bc1() { continue; }
                if pj.start_byte <= target.start_byte && target.end_byte <= pj.end_byte && (pj.start_byte, pj.end_byte) != (target.start_byte, target.end_byte) {
                    hsup = true;
                    nd = nd.saturating_add(1);
                } else if target.start_byte <= pj.start_byte && pj.end_byte <= target.end_byte && (pj.start_byte, pj.end_byte) != (target.start_byte, target.end_byte) {
                    hsub = true;
                }
            }
            let _ = sup_prefix;
            sup_prefix += 1;
            (hsup, hsub, nd)
        };

        let (telemetry, regime) = if causal_only {
            let ooo_f = ledger.obs_ooo_before[i];
            let rep_f = ledger.obs_rep_before[i];
            let gain = ((1.0 - 0.65 * ooo_f).clamp(0.35, 1.0)
                * (0.75 + 0.25 * rep_f).clamp(0.75, 1.0))
            .clamp(0.35, 1.0);
            let rm = RegimeModulation {
                policy: RegimePolicy::Rg3ContinuousRegimeModulated,
                regime_class: ObservableRegimeClass::MixedSectionNarrative,
                gain_scale: gain,
                preserve_floor_shift: (0.10 * ooo_f).clamp(0.0, 0.08),
                require_strict_corroboration: ooo_f >= 0.40,
            };
            let mut tm = ObservableRegimeTelemetry::default();
            tm.pass1_ooo_fraction = ooo_f;
            tm.pass1_repeat_surface_fraction = rep_f;
            (tm, rm)
        } else {
            (off_tel.clone(), off_regime)
        };

        // 1. Certified Stopping (`STOP_CERTIFIED`) BEFORE read!
        if gen.cfg.use_certified_stop
            && cert_stop_zero_alloc(&target, &arena.candidates, cap, &regime, gen.cfg.auth_clip_b)
        {
            ledger.stop_counts[StopReason::StopCertified.index()] += 1;
            arena.decisions.push(finalize_single_decision(
                &target,
                0.0,
                [0.0; 4],
                false,
                0,
                0,
                cap,
                true,
            ));
            if causal_only {
                write_candidate_causal_slabs(i, &target, ws, &dcfg, arena, &mut ledger.demand);
            }
            continue;
        }

        // 2. Build 40-dim pre-action vector strictly from target observables (no witness leakage!)
        let b_cnt = match op_cands {
            Some(cands) => {
                let oc = &cands[target.cand_idx as usize];
                [oc.base_feat_count, oc.rf3_feat_count, oc.rf1_feat_count]
            }
            None => [0, 0, 0],
        };
        let bucket_other = if causal_only {
            ledger.lower_counts_prior[i] as usize
        } else {
            let lid = target.lower_surf_id as usize;
            if lid < n_keys {
                ledger.lower_counts[lid].saturating_sub(1) as usize
            } else {
                0
            }
        };
        let bx = extract_cand_base_features_stack(
            &target,
            ws.text,
            sent_cnt,
            exec_mode,
            ledger.obs_ooo_before[i],
            ledger.obs_rep_before[i],
            bucket_other,
            has_super_i,
            has_sub_i,
            nest_depth_i,
            b_cnt,
        );
        let mut pre_x = [0.0f64; D_PRE_ACTION];
        pre_x[..D_CAND_BASE].copy_from_slice(&bx);
        pre_x[D_CAND_BASE] = adm_density.min(1.0);
        pre_x[D_CAND_BASE + 1] = telemetry.pass1_deferred_fraction;
        pre_x[D_CAND_BASE + 2] = telemetry.pass1_ooo_fraction;
        pre_x[D_CAND_BASE + 3] = telemetry.pass1_repeat_surface_fraction;
        pre_x[D_CAND_BASE + 4] = doc_mq;
        pre_x[D_CAND_BASE + 5] = doc_def_fr;

        let u_a3 = gen.active_conseq_a3_dd4.predict_u_cost(
            &pre_x,
            gen.cfg.use_calibrated_conseq,
            gen.cfg.lambda_d,
            gen.cfg.mu,
        );
        let u_a6 = if gen.cfg.use_two_step_scout {
            gen.active_conseq_a6_scout.predict_u_cost(
                &pre_x,
                gen.cfg.use_calibrated_conseq,
                gen.cfg.lambda_d,
                gen.cfg.mu,
            )
        } else {
            f64::NEG_INFINITY
        };

        if u_a3 <= 0.0 && u_a6 <= 0.0 {
            ledger.stop_counts[StopReason::StopPolicy.index()] += 1;
            arena.decisions.push(finalize_single_decision(
                &target,
                0.0,
                [0.0; 4],
                false,
                0,
                0,
                cap,
                true,
            ));
            if causal_only {
                write_candidate_causal_slabs(i, &target, ws, &dcfg, arena, &mut ledger.demand);
            }
            continue;
        }

        // 3. Retrieve witnesses into `arena.retrieved` (1-step or 2-step Scout->Probe)
        let use_scout = gen.cfg.use_two_step_scout && u_a6 >= u_a3;
        if use_scout {
            let _ = if causal_only {
                lazy_retrieve_causal_streaming(i, ws, &scout_dcfg, arena, &mut ledger.demand)?
            } else {
                lazy_retrieve_offline(i, ws, &scout_dcfg, &regime, arena, &mut ledger.demand)?
            };
            ledger.postings_retained += arena.retrieved.len() as u64;
            let (gs, dzs, _, _, _) = compute_zero_alloc_ei5_delta(
                ws.text,
                &target,
                &arena.retrieved,
                &telemetry,
                &regime,
                &gen.cfg,
                gen,
                &dcfg.sel_cfg,
            );
            let mut z_s = target.z_t;
            for k in 0..4 {
                z_s[k] += gs * dzs[k];
            }
            let (rp_s, _) = stable_log_softmax_4(z_s).unwrap_or(([0.25; 4], [-1.386; 4]));
            let mut sorted_s = rp_s;
            sorted_s.sort_by(|a, b| b.total_cmp(a));
            let need_escalate = arena.retrieved.is_empty()
                || (sorted_s[0] >= cap.tau_defer - 0.10 && sorted_s[0] - sorted_s[1] < 0.25);
            if need_escalate {
                let first_len = arena.retrieved.len();
                let _ = if causal_only {
                    lazy_retrieve_causal_streaming(i, ws, &dcfg, arena, &mut ledger.demand)?
                } else {
                    lazy_retrieve_offline(i, ws, &dcfg, &regime, arena, &mut ledger.demand)?
                };
                ledger.postings_retained += arena.retrieved.len().saturating_sub(first_len) as u64;
            }
        } else {
            let _ = if causal_only {
                lazy_retrieve_causal_streaming(i, ws, &dcfg, arena, &mut ledger.demand)?
            } else {
                lazy_retrieve_offline(i, ws, &dcfg, &regime, arena, &mut ledger.demand)?
            };
            ledger.postings_retained += arena.retrieved.len() as u64;
        }

        // 4. EI5 Authority + Scalar L4 Gate
        let read_cnt = arena.retrieved.len() as u16;
        let (g_fin, dz_fin, auth_veto, no_evid, used_cnt) = compute_zero_alloc_ei5_delta(
            ws.text,
            &target,
            &arena.retrieved,
            &telemetry,
            &regime,
            &gen.cfg,
            gen,
            &dcfg.sel_cfg,
        );
        if no_evid {
            ledger.stop_counts[StopReason::StopNoEvidence.index()] += 1;
        } else if auth_veto {
            ledger.stop_counts[StopReason::StopAuthority.index()] += 1;
        } else if g_fin == 0.0 {
            ledger.stop_counts[StopReason::StopPolicy.index()] += 1;
        }

        let dec = finalize_single_decision(
            &target,
            g_fin,
            dz_fin,
            auth_veto,
            read_cnt,
            used_cnt,
            cap,
            true,
        );
        arena.decisions.push(dec);

        // Step 5 (Causal): Write frozen Pass-1 witness ONLY AFTER evaluating candidate `i`!
        if causal_only {
            write_candidate_causal_slabs(i, &target, ws, &dcfg, arena, &mut ledger.demand);
        }
    }

    if causal_only {
        finalize_causal_ledger_totals(arena, &mut ledger.demand);
    }
    ledger.peak_scratch_bytes = ledger.peak_scratch_bytes.max(ledger.allocated_bytes());
    Ok(off_regime)
}

/// Convenience helper over `OperationalDocument` using `borrow_from_operational_doc` +
/// `execute_wm01dr_native_prepared` (shared path with native runtime benchmarks!).
pub fn evaluate_wm01dr_on_op_doc(
    doc: &OperationalDocument,
    cap: &ComposedCapsule,
    gen: &Wm01drLearnedGeneration,
    exec_mode: ExecutionMode,
    mask_zero_evidence: bool,
    disabled_base: bool,
    arena: &mut DemandScratchArena,
    ledger: &mut Wm01drNativeLedger,
) -> Result<Vec<(RecognitionDisposition, bool)>, DemandError> {
    arena.reset();
    let ws = borrow_from_operational_doc(doc, arena)?;
    let _ = execute_wm01dr_native_prepared(
        &ws,
        Some(&doc.candidates),
        cap,
        gen,
        exec_mode,
        mask_zero_evidence,
        disabled_base,
        arena,
        ledger,
    )?;
    let mut out: Vec<(RecognitionDisposition, bool)> = doc
        .candidates
        .iter()
        .map(|c| (c.frozen_disposition, false))
        .collect();
    for d in &arena.decisions {
        let idx = d.cand_idx as usize;
        if idx < out.len() {
            out[idx] = (d.post_disposition, d.g_entity > 0.0);
        }
    }
    arena.reset();
    Ok(out)
}
