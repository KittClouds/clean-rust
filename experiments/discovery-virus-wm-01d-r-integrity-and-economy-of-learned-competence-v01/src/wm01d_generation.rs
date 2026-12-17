//! Stage D8: Immutable Learned-Capability Research Generation (`.wm01dgen`) & Lifecycle Manager.
//!
//! Binds immutably to `DVRVGEN2` (`91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb`)
//! and `wm01d.features.base34_sit20_pair22/v1`.
//! Supports: `locate -> validate -> decode -> bind -> activate_research_instance -> execute ->
//! disable -> reset_document_state -> retire -> restore -> release`.
//! Zero persistent runtime weight writes, zero base mutation, fail-closed finite/dimension checks,
//! and bit-exact frozen parity when disabled.

use std::fs;
use std::path::Path;

use crate::corpus_synth::EntityClass;
use crate::kernel_m2::{stable_log_softmax_4, stable_sigmoid, RecognitionDisposition};
use crate::lifecycle::{
    PINNED_DVRVGEN2_GENERATION_ID, PINNED_DVRVGEN2_SHA256,
};
use crate::sha256;
use crate::wm01d_features::{D_CAND_BASE, D_REL_NULL, D_REL_PAIR, D_SIT_EVID, FEATURE_SCHEMA_ID};
use crate::wm01d_math::sigmoid;

pub const WM01DGEN_MAGIC: [u8; 4] = *b"WM1D";
pub const WM01DGEN_FORMAT_VERSION: u32 = 1;

#[derive(Clone, Debug, PartialEq)]
pub struct LinearParamsF32 {
    pub mean: Vec<f32>,
    pub inv_std: Vec<f32>,
    pub weights: Vec<f32>,
    pub bias: f32,
}

impl LinearParamsF32 {
    pub fn empty(d: usize) -> Self {
        Self {
            mean: vec![0.0; d],
            inv_std: vec![0.0; d],
            weights: vec![0.0; d],
            bias: 0.0,
        }
    }

    #[inline]
    pub fn logit_f64(&self, x: &[f64]) -> f64 {
        let mut z = self.bias as f64;
        for j in 0..self.weights.len().min(x.len()) {
            let xj = (x[j] - self.mean[j] as f64) * (self.inv_std[j] as f64);
            z += (self.weights[j] as f64) * xj;
        }
        z
    }

    pub fn is_finite_and_len(&self, expected_d: usize) -> bool {
        self.mean.len() == expected_d
            && self.inv_std.len() == expected_d
            && self.weights.len() == expected_d
            && self.bias.is_finite()
            && self.mean.iter().all(|v| v.is_finite())
            && self.inv_std.iter().all(|v| v.is_finite())
            && self.weights.iter().all(|v| v.is_finite())
    }

    pub fn coeff_bytes(&self) -> usize {
        (self.mean.len() + self.inv_std.len() + self.weights.len() + 1) * 4
    }
}

/// Complete immutable Phase D learned overlay parameters.
#[derive(Clone, Debug)]
pub struct Wm01dLearnedGeneration {
    pub policy_id: String,
    pub parent_generation_id: String,
    pub parent_generation_sha256: String,
    pub feature_schema_id: String,
    pub enable_l1_reliability: bool,
    pub enable_l2_compatibility: bool,
    pub enable_l3_recruitment: bool,
    pub enable_l4_interpretation: bool,
    // L1: Reliability weights (`R_e`, `R_t`, `R_u` over `D_CAND_BASE = 34`)
    pub rel_e: LinearParamsF32,
    pub rel_t: LinearParamsF32,
    pub rel_u: LinearParamsF32,
    // L2: Compatibility pair (`D_REL_PAIR = 22`) & null (`D_REL_NULL = 12`)
    pub compat_pair: LinearParamsF32,
    pub compat_null: LinearParamsF32,
    pub compat_prob_threshold: f32,
    // L3: Computational recruitment action-value (`Stop vs DD4 vs Prop+Compat` over `D_CAND_BASE = 34`)
    pub recruit_utility_dd4: LinearParamsF32,
    pub recruit_utility_prop: LinearParamsF32,
    pub recruit_lambda_cost: f32,
    // L4: Context-conditioned interpretation:
    // - Entity gate `g_e(sit[0..18])` + `dz_e_4class(sit[0..18])`
    // - Regime gate `g_r(base)` + `dz_r_4class(sit[18..20])`
    // - Optional compact low-rank factors `U (d_base x r)`, `V (d_sit x r)`
    pub interp_gate_e: LinearParamsF32, // D_SIT_EVID = 20
    pub interp_dz_e_cls: [LinearParamsF32; 4], // D_SIT_EVID = 20 (entity slots only active if E != empty)
    pub interp_dz_adm: LinearParamsF32, // D_CAND_BASE + D_SIT_EVID = 54
    pub rank: usize,
    pub u_factor: Vec<f32>, // D_CAND_BASE * rank
    pub v_factor: Vec<f32>, // D_SIT_EVID * rank
    pub payload_sha256: String,
}

impl Wm01dLearnedGeneration {
    pub fn total_coeff_bytes(&self) -> usize {
        let mut b = 0usize;
        b += self.rel_e.coeff_bytes() + self.rel_t.coeff_bytes() + self.rel_u.coeff_bytes();
        b += self.compat_pair.coeff_bytes() + self.compat_null.coeff_bytes() + 4;
        b += self.recruit_utility_dd4.coeff_bytes() + self.recruit_utility_prop.coeff_bytes() + 4;
        b += self.interp_gate_e.coeff_bytes() + self.interp_dz_adm.coeff_bytes();
        for c in &self.interp_dz_e_cls {
            b += c.coeff_bytes();
        }
        b += (self.u_factor.len() + self.v_factor.len()) * 4;
        b
    }

    pub fn parameter_count(&self) -> usize {
        self.total_coeff_bytes() / 4
    }

    pub fn validate(&self) -> Result<(), String> {
        if self.parent_generation_id != PINNED_DVRVGEN2_GENERATION_ID
            || self.parent_generation_sha256 != PINNED_DVRVGEN2_SHA256
        {
            return Err(format!(
                "GenerationBindingMismatch: expected {PINNED_DVRVGEN2_GENERATION_ID} ({PINNED_DVRVGEN2_SHA256}), got {} ({})",
                self.parent_generation_id, self.parent_generation_sha256
            ));
        }
        if self.feature_schema_id != FEATURE_SCHEMA_ID {
            return Err(format!(
                "FeatureSchemaMismatch: expected {FEATURE_SCHEMA_ID}, got {}",
                self.feature_schema_id
            ));
        }
        if !self.rel_e.is_finite_and_len(D_CAND_BASE)
            || !self.rel_t.is_finite_and_len(D_CAND_BASE)
            || !self.rel_u.is_finite_and_len(D_CAND_BASE)
        {
            return Err("InvalidOrNonFinite L1 reliability weights".into());
        }
        if !self.compat_pair.is_finite_and_len(D_REL_PAIR)
            || !self.compat_null.is_finite_and_len(D_REL_NULL)
            || !self.compat_prob_threshold.is_finite()
        {
            return Err("InvalidOrNonFinite L2 compatibility weights".into());
        }
        if !self.recruit_utility_dd4.is_finite_and_len(D_CAND_BASE)
            || !self.recruit_utility_prop.is_finite_and_len(D_CAND_BASE)
            || !self.recruit_lambda_cost.is_finite()
        {
            return Err("InvalidOrNonFinite L3 recruitment weights".into());
        }
        if !self.interp_gate_e.is_finite_and_len(D_SIT_EVID)
            || !self.interp_dz_adm.is_finite_and_len(D_CAND_BASE + D_SIT_EVID)
            || self.interp_dz_e_cls.iter().any(|m| !m.is_finite_and_len(D_SIT_EVID))
        {
            return Err("InvalidOrNonFinite L4 interpretation weights".into());
        }
        if self.rank > 16
            || self.u_factor.len() != D_CAND_BASE * self.rank
            || self.v_factor.len() != D_SIT_EVID * self.rank
            || !self.u_factor.iter().chain(self.v_factor.iter()).all(|v| v.is_finite())
        {
            return Err("InvalidOrNonFinite low-rank factor dimensions or values".into());
        }
        Ok(())
    }

    pub fn encode_bytes(&self) -> Result<Vec<u8>, String> {
        self.validate()?;
        let mut payload = Vec::new();
        let push_str = |buf: &mut Vec<u8>, s: &str| {
            let b = s.as_bytes();
            buf.extend_from_slice(&(b.len() as u32).to_le_bytes());
            buf.extend_from_slice(b);
        };
        let push_lin = |buf: &mut Vec<u8>, lp: &LinearParamsF32| {
            buf.extend_from_slice(&(lp.weights.len() as u32).to_le_bytes());
            for v in &lp.mean {
                buf.extend_from_slice(&v.to_le_bytes());
            }
            for v in &lp.inv_std {
                buf.extend_from_slice(&v.to_le_bytes());
            }
            for v in &lp.weights {
                buf.extend_from_slice(&v.to_le_bytes());
            }
            buf.extend_from_slice(&lp.bias.to_le_bytes());
        };

        push_str(&mut payload, &self.policy_id);
        push_str(&mut payload, &self.parent_generation_id);
        push_str(&mut payload, &self.parent_generation_sha256);
        push_str(&mut payload, &self.feature_schema_id);
        let flags = (self.enable_l1_reliability as u8)
            | ((self.enable_l2_compatibility as u8) << 1)
            | ((self.enable_l3_recruitment as u8) << 2)
            | ((self.enable_l4_interpretation as u8) << 3);
        payload.push(flags);
        push_lin(&mut payload, &self.rel_e);
        push_lin(&mut payload, &self.rel_t);
        push_lin(&mut payload, &self.rel_u);
        push_lin(&mut payload, &self.compat_pair);
        push_lin(&mut payload, &self.compat_null);
        payload.extend_from_slice(&self.compat_prob_threshold.to_le_bytes());
        push_lin(&mut payload, &self.recruit_utility_dd4);
        push_lin(&mut payload, &self.recruit_utility_prop);
        payload.extend_from_slice(&self.recruit_lambda_cost.to_le_bytes());
        push_lin(&mut payload, &self.interp_gate_e);
        for c in &self.interp_dz_e_cls {
            push_lin(&mut payload, c);
        }
        push_lin(&mut payload, &self.interp_dz_adm);
        payload.extend_from_slice(&(self.rank as u32).to_le_bytes());
        for &v in &self.u_factor {
            payload.extend_from_slice(&v.to_le_bytes());
        }
        for &v in &self.v_factor {
            payload.extend_from_slice(&v.to_le_bytes());
        }

        let csum = sha256::digest(&payload);
        let mut out = Vec::with_capacity(8 + payload.len() + 32);
        out.extend_from_slice(&WM01DGEN_MAGIC);
        out.extend_from_slice(&WM01DGEN_FORMAT_VERSION.to_le_bytes());
        out.extend_from_slice(&(payload.len() as u32).to_le_bytes());
        out.extend_from_slice(&payload);
        out.extend_from_slice(&csum);
        Ok(out)
    }

    pub fn decode_bytes(bytes: &[u8]) -> Result<Self, String> {
        if bytes.len() < 12 + 32 {
            return Err("truncated wm01dgen buffer".into());
        }
        if bytes[0..4] != WM01DGEN_MAGIC {
            return Err("invalid WM1D magic".into());
        }
        let ver = u32::from_le_bytes(bytes[4..8].try_into().unwrap());
        if ver != WM01DGEN_FORMAT_VERSION {
            return Err(format!("unsupported version {ver}"));
        }
        let plen = u32::from_le_bytes(bytes[8..12].try_into().unwrap()) as usize;
        if bytes.len() != 12 + plen + 32 {
            return Err(format!("length mismatch: expected {}, got {}", 12 + plen + 32, bytes.len()));
        }
        let payload = &bytes[12..12 + plen];
        let got_csum = &bytes[12 + plen..];
        let exp_csum = sha256::digest(payload);
        if got_csum != exp_csum {
            return Err("ChecksumMismatch in wm01dgen payload".into());
        }

        let mut pos = 0usize;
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
        let read_lin = |p: &mut usize, exp_d: usize| -> Result<LinearParamsF32, String> {
            let d = read_u32(p)? as usize;
            if d != exp_d {
                return Err(format!("dim mismatch: expected {exp_d}, got {d}"));
            }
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

        let policy_id = read_str(&mut pos)?;
        let parent_generation_id = read_str(&mut pos)?;
        let parent_generation_sha256 = read_str(&mut pos)?;
        let feature_schema_id = read_str(&mut pos)?;
        if pos >= payload.len() {
            return Err("eof flags".into());
        }
        let flags = payload[pos];
        pos += 1;
        let rel_e = read_lin(&mut pos, D_CAND_BASE)?;
        let rel_t = read_lin(&mut pos, D_CAND_BASE)?;
        let rel_u = read_lin(&mut pos, D_CAND_BASE)?;
        let compat_pair = read_lin(&mut pos, D_REL_PAIR)?;
        let compat_null = read_lin(&mut pos, D_REL_NULL)?;
        let compat_prob_threshold = read_f32(&mut pos)?;
        let recruit_utility_dd4 = read_lin(&mut pos, D_CAND_BASE)?;
        let recruit_utility_prop = read_lin(&mut pos, D_CAND_BASE)?;
        let recruit_lambda_cost = read_f32(&mut pos)?;
        let interp_gate_e = read_lin(&mut pos, D_SIT_EVID)?;
        let c0 = read_lin(&mut pos, D_SIT_EVID)?;
        let c1 = read_lin(&mut pos, D_SIT_EVID)?;
        let c2 = read_lin(&mut pos, D_SIT_EVID)?;
        let c3 = read_lin(&mut pos, D_SIT_EVID)?;
        let interp_dz_adm = read_lin(&mut pos, D_CAND_BASE + D_SIT_EVID)?;
        let rank = read_u32(&mut pos)? as usize;
        if rank > 16 {
            return Err(format!("invalid rank {rank}"));
        }
        let mut u_factor = Vec::with_capacity(D_CAND_BASE * rank);
        let mut v_factor = Vec::with_capacity(D_SIT_EVID * rank);
        for _ in 0..(D_CAND_BASE * rank) {
            u_factor.push(read_f32(&mut pos)?);
        }
        for _ in 0..(D_SIT_EVID * rank) {
            v_factor.push(read_f32(&mut pos)?);
        }
        if pos != payload.len() {
            return Err("trailing payload bytes".into());
        }
        let g = Self {
            policy_id,
            parent_generation_id,
            parent_generation_sha256,
            feature_schema_id,
            enable_l1_reliability: (flags & 1) != 0,
            enable_l2_compatibility: (flags & 2) != 0,
            enable_l3_recruitment: (flags & 4) != 0,
            enable_l4_interpretation: (flags & 8) != 0,
            rel_e,
            rel_t,
            rel_u,
            compat_pair,
            compat_null,
            compat_prob_threshold,
            recruit_utility_dd4,
            recruit_utility_prop,
            recruit_lambda_cost,
            interp_gate_e,
            interp_dz_e_cls: [c0, c1, c2, c3],
            interp_dz_adm,
            rank,
            u_factor,
            v_factor,
            payload_sha256: sha256::digest_hex(payload),
        };
        g.validate()?;
        Ok(g)
    }

    /// Evaluate L4 adjustment on one candidate strictly preserving zero-evidence identity:
    /// when `has_entity_evidence == false`, all entity & interaction terms are identically 0.0!
    pub fn apply_l4_to_logits(
        &self,
        has_entity_evidence: bool,
        base_x: &[f64; D_CAND_BASE],
        sit_h: &[f64; D_SIT_EVID],
        frozen_z_e: f64,
        frozen_z_t: [f64; 4],
        frozen_u: f64,
        tau_exist: f64,
        tau_u: f64,
        tau_defer: f64,
        use_deferral: bool,
        sp7_dz_t: [f64; 4],
        sp7_g: f64,
    ) -> (RecognitionDisposition, f64, f64) {
        if !self.enable_l4_interpretation || !has_entity_evidence {
            // Exact frozen fallback if L4 disabled OR no eligible entity evidence!
            let dz = if has_entity_evidence { sp7_dz_t } else { [0.0; 4] };
            let g = if has_entity_evidence { sp7_g } else { 0.0 };
            let mut z_t = frozen_z_t;
            for k in 0..4 {
                z_t[k] += g * dz[k];
            }
            let q = stable_sigmoid(frozen_z_e).unwrap_or(0.5);
            let disp = if q < tau_exist {
                RecognitionDisposition::NonEntity
            } else if frozen_u < tau_u {
                RecognitionDisposition::EntityOutOfOntology
            } else {
                let (probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
                let mut best_k = 0usize;
                for k in 1..4 {
                    if probs[k] > probs[best_k] {
                        best_k = k;
                    }
                }
                if use_deferral && probs[best_k] < tau_defer {
                    RecognitionDisposition::EntityTypeUnknown
                } else {
                    RecognitionDisposition::EntityTyped(EntityClass::from_index(best_k))
                }
            };
            let (probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
            let btp = probs.into_iter().fold(0.0f64, f64::max);
            return (disp, btp, g);
        }

        // Entity evidence present AND L4 enabled: evaluate learned gate + additive class residual + low-rank interaction
        let ge = sigmoid(self.interp_gate_e.logit_f64(sit_h));
        let mut z_t = frozen_z_t;
        // Factorized bilinear interaction evaluated directly without materializing dense w_eff
        let mut inter_scalar = 0.0f64;
        if self.rank > 0 {
            let mut px = [0.0f64; 16];
            let mut ph = [0.0f64; 16];
            for j in 0..D_CAND_BASE {
                let xj = base_x[j];
                for r in 0..self.rank {
                    px[r] += (self.u_factor[j * self.rank + r] as f64) * xj;
                }
            }
            for j in 0..D_SIT_EVID {
                let hj = sit_h[j];
                for r in 0..self.rank {
                    ph[r] += (self.v_factor[j * self.rank + r] as f64) * hj;
                }
            }
            for r in 0..self.rank {
                inter_scalar += px[r] * ph[r];
            }
        }
        for k in 0..4 {
            let learned_cls = self.interp_dz_e_cls[k].logit_f64(sit_h);
            let blend = 0.5 * sp7_g * sp7_dz_t[k] + ge * (learned_cls + 0.1 * inter_scalar);
            z_t[k] += blend;
        }
        let q = stable_sigmoid(frozen_z_e).unwrap_or(0.5);
        let disp = if q < tau_exist {
            RecognitionDisposition::NonEntity
        } else if frozen_u < tau_u {
            RecognitionDisposition::EntityOutOfOntology
        } else {
            let (probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
            let mut best_k = 0usize;
            for k in 1..4 {
                if probs[k] > probs[best_k] {
                    best_k = k;
                }
            }
            if use_deferral && probs[best_k] < tau_defer {
                RecognitionDisposition::EntityTypeUnknown
            } else {
                RecognitionDisposition::EntityTyped(EntityClass::from_index(best_k))
            }
        };
        let (probs, _) = stable_log_softmax_4(z_t).unwrap_or(([0.25; 4], [-1.386; 4]));
        let btp = probs.into_iter().fold(0.0f64, f64::max);
        (disp, btp, ge)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum GenerationLifecycleState {
    Unloaded,
    Located,
    Validated,
    Bound,
    ActiveResearchOnly,
    DisabledFrozenParity,
    Retired,
    Released,
}

#[derive(Debug)]
pub struct Wm01dGenerationManager {
    pub state: GenerationLifecycleState,
    pub located_bytes: Option<Vec<u8>>,
    pub active: Option<Wm01dLearnedGeneration>,
    pub retired: Option<Wm01dLearnedGeneration>,
    pub audit_log: Vec<String>,
    pub doc_state_resets: u64,
}

impl Default for Wm01dGenerationManager {
    fn default() -> Self {
        Self::new()
    }
}

impl Wm01dGenerationManager {
    pub fn new() -> Self {
        Self {
            state: GenerationLifecycleState::Unloaded,
            located_bytes: None,
            active: None,
            retired: None,
            audit_log: Vec::new(),
            doc_state_resets: 0,
        }
    }

    pub fn locate_file(&mut self, path: &Path) -> Result<usize, String> {
        let b = fs::read(path).map_err(|e| format!("LOCATE failed {}: {e}", path.display()))?;
        let n = b.len();
        self.located_bytes = Some(b);
        self.state = GenerationLifecycleState::Located;
        self.audit_log.push(format!("LOCATE_FILE len={n}"));
        Ok(n)
    }

    pub fn locate_bytes(&mut self, bytes: Vec<u8>) {
        let n = bytes.len();
        self.located_bytes = Some(bytes);
        self.state = GenerationLifecycleState::Located;
        self.audit_log.push(format!("LOCATE_BYTES len={n}"));
    }

    pub fn validate_and_decode(&mut self) -> Result<Wm01dLearnedGeneration, String> {
        let raw = self
            .located_bytes
            .as_deref()
            .ok_or("VALIDATE failed: no located bytes")?;
        let gen = Wm01dLearnedGeneration::decode_bytes(raw)?;
        self.state = GenerationLifecycleState::Validated;
        self.audit_log
            .push(format!("VALIDATE_DECODE ok policy={}", gen.policy_id));
        Ok(gen)
    }

    pub fn bind_and_activate_research(
        &mut self,
        gen: Wm01dLearnedGeneration,
        is_production_consumer: bool,
    ) -> Result<(), String> {
        if is_production_consumer {
            self.audit_log.push("REJECT_PRODUCTION_ACTIVATION".into());
            return Err("AuthorizationDenied: WM01D research generation forbidden in production consumers".into());
        }
        gen.validate()?;
        self.state = GenerationLifecycleState::Bound;
        if let Some(prev) = self.active.take() {
            self.retired = Some(prev);
        }
        self.active = Some(gen);
        self.state = GenerationLifecycleState::ActiveResearchOnly;
        self.audit_log.push("ACTIVATE_RESEARCH_INSTANCE ok".into());
        Ok(())
    }

    pub fn disable(&mut self) {
        self.state = GenerationLifecycleState::DisabledFrozenParity;
        self.audit_log.push("DISABLE -> frozen parity".into());
    }

    pub fn enable(&mut self) -> Result<(), String> {
        if self.active.is_some() {
            self.state = GenerationLifecycleState::ActiveResearchOnly;
            self.audit_log.push("ENABLE research instance".into());
            Ok(())
        } else {
            Err("no bound active generation".into())
        }
    }

    pub fn reset_document_state(&mut self) {
        self.doc_state_resets += 1;
    }

    pub fn retire(&mut self) -> Result<(), String> {
        let prev = self.active.take().ok_or("RETIRE failed: no active generation")?;
        self.retired = Some(prev);
        self.state = GenerationLifecycleState::Retired;
        self.audit_log.push("RETIRE ok".into());
        Ok(())
    }

    pub fn restore(&mut self) -> Result<(), String> {
        let prev = self.retired.take().ok_or("RESTORE failed: no retired generation")?;
        if let Some(cur) = self.active.take() {
            self.retired = Some(cur);
        }
        self.active = Some(prev);
        self.state = GenerationLifecycleState::ActiveResearchOnly;
        self.audit_log.push("RESTORE ok".into());
        Ok(())
    }

    pub fn release(&mut self) {
        self.active = None;
        self.retired = None;
        self.located_bytes = None;
        self.state = GenerationLifecycleState::Released;
        self.audit_log.push("RELEASE ok".into());
    }

    pub fn active_if_enabled(&self) -> Option<&Wm01dLearnedGeneration> {
        if self.state == GenerationLifecycleState::ActiveResearchOnly {
            self.active.as_ref()
        } else {
            None
        }
    }
}
