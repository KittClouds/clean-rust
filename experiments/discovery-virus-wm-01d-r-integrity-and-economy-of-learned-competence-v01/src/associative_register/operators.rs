//! Exact mathematical operators for AM0..AM5 associative registers,
//! WB-NC35 zero-norm key handling, WB-NC36 non-finite/overflow guard,
//! norm diagnostics, and scope-conditioned resets.

use std::collections::BTreeMap;
use std::fmt;

use crate::associative_register::ledger::{
    AssociativeMemoryLedger, PayloadEncoding, QuantizedMatrixPayload,
};

pub const DEFAULT_ZERO_NORM_EPS: f64 = 1e-12;

/// Fail-closed error type for associative register validation and updates.
#[derive(Clone, Debug, PartialEq)]
pub enum AssociativeError {
    ZeroDimensions {
        d_key: usize,
        d_val: usize,
    },
    DimensionMismatch {
        field: &'static str,
        expected: usize,
        actual: usize,
    },
    NonFiniteInput {
        field: &'static str,
        index: Option<usize>,
    },
    ZeroNormKey {
        field: &'static str,
        norm: f64,
        eps: f64,
    },
    InvalidParameter {
        name: &'static str,
        value: f64,
        constraint: &'static str,
    },
    OverflowOrNormBoundExceeded {
        frobenius_norm: f64,
        max_frobenius_norm: Option<f64>,
    },
    ScopeNotFound(ScopeId),
}

impl fmt::Display for AssociativeError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::ZeroDimensions { d_key, d_val } => {
                write!(f, "zero register dimensions d_key={d_key}, d_val={d_val}")
            }
            Self::DimensionMismatch {
                field,
                expected,
                actual,
            } => write!(f, "dimension mismatch for {field}: expected {expected}, got {actual}"),
            Self::NonFiniteInput { field, index } => match index {
                Some(i) => write!(f, "WB-NC36 non-finite float in {field}[{i}]"),
                None => write!(f, "WB-NC36 non-finite float in {field}"),
            },
            Self::ZeroNormKey { field, norm, eps } => {
                write!(f, "WB-NC35 zero-norm key in {field}: ||k||_2={norm:.3e} <= {eps:.3e}")
            }
            Self::InvalidParameter {
                name,
                value,
                constraint,
            } => write!(f, "invalid parameter {name}={value}: requires {constraint}"),
            Self::OverflowOrNormBoundExceeded {
                frobenius_norm,
                max_frobenius_norm,
            } => write!(
                f,
                "WB-NC36 state overflow or bound exceeded: ||S||_F={frobenius_norm}, limit={max_frobenius_norm:?}"
            ),
            Self::ScopeNotFound(s) => write!(f, "scope not found: {s:?}"),
        }
    }
}

impl std::error::Error for AssociativeError {}

/// Policy for WB-NC35 zero-norm key writes.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ZeroNormPolicy {
    /// Reject zero-norm key write with `Err(AssociativeError::ZeroNormKey)`.
    RejectError,
    /// Skip zero-norm key write as an explicit no-op (`Ok(WriteReport { applied: false, .. })`).
    SkipNoOp,
}

/// Configuration for `AssociativeRegister`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct AssociativeConfig {
    pub d_key: usize,
    pub d_val: usize,
    pub zero_norm_eps: f64,
    pub zero_norm_policy: ZeroNormPolicy,
    pub max_frobenius_norm: Option<f64>,
}

impl AssociativeConfig {
    pub fn new(d_key: usize, d_val: usize) -> Self {
        Self {
            d_key,
            d_val,
            zero_norm_eps: DEFAULT_ZERO_NORM_EPS,
            zero_norm_policy: ZeroNormPolicy::SkipNoOp,
            max_frobenius_norm: None,
        }
    }

    pub fn validate(&self) -> Result<(), AssociativeError> {
        if self.d_key == 0 || self.d_val == 0 {
            return Err(AssociativeError::ZeroDimensions {
                d_key: self.d_key,
                d_val: self.d_val,
            });
        }
        if !self.zero_norm_eps.is_finite() || self.zero_norm_eps <= 0.0 {
            return Err(AssociativeError::InvalidParameter {
                name: "zero_norm_eps",
                value: self.zero_norm_eps,
                constraint: "finite and > 0.0",
            });
        }
        if let Some(m) = self.max_frobenius_norm {
            if !m.is_finite() || m <= 0.0 {
                return Err(AssociativeError::InvalidParameter {
                    name: "max_frobenius_norm",
                    value: m,
                    constraint: "finite and > 0.0",
                });
            }
        }
        Ok(())
    }
}

/// AM0..AM4 operator family tag.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AmMode {
    Am0OuterProduct,
    Am1GlobalDecay,
    Am2NormalizedDelta,
    Am3ReliabilityGatedDelta,
    Am4SelectiveErasure,
}

impl AmMode {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Am0OuterProduct => "AM0_OUTER_PRODUCT",
            Self::Am1GlobalDecay => "AM1_GLOBAL_DECAY",
            Self::Am2NormalizedDelta => "AM2_NORMALIZED_DELTA",
            Self::Am3ReliabilityGatedDelta => "AM3_RELIABILITY_GATED_DELTA",
            Self::Am4SelectiveErasure => "AM4_SELECTIVE_ERASURE",
        }
    }
}

/// Separate write-gate inputs for AM3 (`surprise != truth`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Am3WriteGate {
    /// Base normalized-delta step size `beta_t` (typically in `[0.0, 1.0]`, allowed `[0.0, 2.0]`).
    pub beta_t: f64,
    /// Evidence confidence `c_w in [0.0, 1.0]`.
    pub confidence: f64,
    /// Source / witness reliability `r_tw in [0.0, 1.0]`.
    pub reliability: f64,
}

impl Am3WriteGate {
    pub fn validate(&self) -> Result<(), AssociativeError> {
        check_finite_scalar("beta_t", self.beta_t)?;
        check_finite_scalar("confidence", self.confidence)?;
        check_finite_scalar("reliability", self.reliability)?;
        if !(0.0..=2.0).contains(&self.beta_t) {
            return Err(AssociativeError::InvalidParameter {
                name: "beta_t",
                value: self.beta_t,
                constraint: "in [0.0, 2.0]",
            });
        }
        if !(0.0..=1.0).contains(&self.confidence) {
            return Err(AssociativeError::InvalidParameter {
                name: "confidence",
                value: self.confidence,
                constraint: "in [0.0, 1.0]",
            });
        }
        if !(0.0..=1.0).contains(&self.reliability) {
            return Err(AssociativeError::InvalidParameter {
                name: "reliability",
                value: self.reliability,
                constraint: "in [0.0, 1.0]",
            });
        }
        Ok(())
    }

    /// Effective write step `beta_eff = beta_t * c_w * r_tw` (independent of surprise magnitude).
    #[inline]
    pub fn effective_beta(&self) -> f64 {
        self.beta_t * self.confidence * self.reliability
    }
}

/// Explicit write authorization token for AM4 (`S_{t+1} = S_tilde + gamma_t v_t k_t^T`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum WriteAuthorization {
    /// Pure erasure only (`gamma_t = 0`): prevents hallucinated replacement values.
    Unauthorized,
    /// Separately authorized write with explicit `gamma_t in [0.0, 2.0]`.
    Authorized { gamma_t: f64 },
}

/// Outcome status of an associative write or erasure operation.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum WriteStatus {
    Applied,
    SkippedZeroNormKey,
    SkippedZeroGate,
    ErasureOnlyUnauthorizedWrite,
}

/// Detailed audit record returned by every write/erase operation.
#[derive(Clone, Debug, PartialEq)]
pub struct WriteReport {
    pub status: WriteStatus,
    pub key_l2_norm: f64,
    pub surprise_l2: f64,
    pub effective_beta: f64,
    pub effective_eta: f64,
    pub frobenius_norm_before: f64,
    pub frobenius_norm_after: f64,
    pub step_after: u64,
}

/// Pure `f64` associative matrix register `S in R^{d_val x d_key}` implementing AM0..AM4.
#[derive(Clone, Debug)]
pub struct AssociativeRegister {
    cfg: AssociativeConfig,
    /// Row-major `d_val x d_key` matrix.
    matrix: Vec<f64>,
    /// Reusable scratch buffer of size `d_val x d_key` for atomic rollback safety (WB-NC36).
    scratch_matrix: Vec<f64>,
    /// Reusable scratch vectors (`d_key` + `2 * d_val`).
    scratch_key: Vec<f64>,
    scratch_pred: Vec<f64>,
    scratch_err: Vec<f64>,
    step_count: u64,
    write_count: u64,
    erasure_count: u64,
    skipped_zero_norm_count: u64,
    skipped_zero_gate_count: u64,
}

impl AssociativeRegister {
    pub fn new(cfg: AssociativeConfig) -> Result<Self, AssociativeError> {
        cfg.validate()?;
        let n = cfg.d_val * cfg.d_key;
        Ok(Self {
            cfg,
            matrix: vec![0.0; n],
            scratch_matrix: vec![0.0; n],
            scratch_key: vec![0.0; cfg.d_key],
            scratch_pred: vec![0.0; cfg.d_val],
            scratch_err: vec![0.0; cfg.d_val],
            step_count: 0,
            write_count: 0,
            erasure_count: 0,
            skipped_zero_norm_count: 0,
            skipped_zero_gate_count: 0,
        })
    }

    pub fn with_dims(d_key: usize, d_val: usize) -> Result<Self, AssociativeError> {
        Self::new(AssociativeConfig::new(d_key, d_val))
    }

    pub fn config(&self) -> AssociativeConfig {
        self.cfg
    }

    pub fn d_key(&self) -> usize {
        self.cfg.d_key
    }

    pub fn d_val(&self) -> usize {
        self.cfg.d_val
    }

    pub fn step_count(&self) -> u64 {
        self.step_count
    }

    pub fn write_count(&self) -> u64 {
        self.write_count
    }

    pub fn erasure_count(&self) -> u64 {
        self.erasure_count
    }

    pub fn skipped_zero_norm_count(&self) -> u64 {
        self.skipped_zero_norm_count
    }

    pub fn skipped_zero_gate_count(&self) -> u64 {
        self.skipped_zero_gate_count
    }

    pub fn matrix_slice(&self) -> &[f64] {
        &self.matrix
    }

    /// Exact reset of matrix state and counters (`AM5` hard reset primitive).
    pub fn reset(&mut self) {
        self.matrix.fill(0.0);
        self.scratch_matrix.fill(0.0);
        self.scratch_key.fill(0.0);
        self.scratch_pred.fill(0.0);
        self.scratch_err.fill(0.0);
        self.step_count = 0;
        self.write_count = 0;
        self.erasure_count = 0;
        self.skipped_zero_norm_count = 0;
        self.skipped_zero_gate_count = 0;
    }

    /// Frobenius norm `||S||_F = sqrt(sum_{i,j} S_{ij}^2)`.
    pub fn frobenius_norm(&self) -> f64 {
        l2_norm(&self.matrix)
    }

    /// Maximum absolute matrix entry `max_{i,j} |S_{ij}|`.
    pub fn max_abs_entry(&self) -> f64 {
        self.matrix.iter().fold(0.0f64, |acc, &x| acc.max(x.abs()))
    }

    /// Deterministic power-iteration estimate of spectral / operator norm `||S||_2 = sigma_max(S)`.
    pub fn spectral_norm_estimate(&self, max_iters: usize, tol: f64) -> f64 {
        let dk = self.cfg.d_key;
        let dv = self.cfg.d_val;
        if self.frobenius_norm() == 0.0 || max_iters == 0 {
            return 0.0;
        }
        // Deterministic initial unit vector combining uniform + index-weighted direction
        let mut q = vec![0.0f64; dk];
        for (j, item) in q.iter_mut().enumerate() {
            *item = 1.0 + 0.01 * ((j + 1) as f64);
        }
        let qn = l2_norm(&q);
        for item in &mut q {
            *item /= qn;
        }

        let mut u = vec![0.0f64; dv];
        let mut v = vec![0.0f64; dk];
        let mut prev_sigma = 0.0f64;

        for _ in 0..max_iters {
            // u = S q
            for (i, u_i) in u.iter_mut().enumerate() {
                let row = &self.matrix[i * dk..(i + 1) * dk];
                *u_i = dot(row, &q);
            }
            let sigma = l2_norm(&u);
            if sigma <= 1e-15 {
                return 0.0;
            }
            for u_i in &mut u {
                *u_i /= sigma;
            }
            // v = S^T u
            v.fill(0.0);
            for (i, &u_i) in u.iter().enumerate() {
                let row = &self.matrix[i * dk..(i + 1) * dk];
                for (j, &s_ij) in row.iter().enumerate() {
                    v[j] += u_i * s_ij;
                }
            }
            let vn = l2_norm(&v);
            if vn <= 1e-15 {
                return sigma;
            }
            for j in 0..dk {
                q[j] = v[j] / vn;
            }
            if (sigma - prev_sigma).abs() <= tol * sigma.max(1.0) {
                return sigma;
            }
            prev_sigma = sigma;
        }
        prev_sigma
    }

    /// Reads raw associative output `S q` (returns exact zeros on zero-norm `q` per WB-NC35).
    pub fn read_raw(&self, q: &[f64]) -> Result<Vec<f64>, AssociativeError> {
        self.validate_key_slice("q", q)?;
        let q_norm = l2_norm(q);
        if q_norm <= self.cfg.zero_norm_eps {
            return Ok(vec![0.0; self.cfg.d_val]);
        }
        let dk = self.cfg.d_key;
        let mut out = vec![0.0; self.cfg.d_val];
        for (i, out_i) in out.iter_mut().enumerate() {
            *out_i = dot(&self.matrix[i * dk..(i + 1) * dk], q);
        }
        check_finite_slice("read_output", &out)?;
        Ok(out)
    }

    /// Reads associative output on normalized query `S (q / ||q||_2)` (exact zero vector on zero-norm `q`).
    pub fn read_normalized(&self, q: &[f64]) -> Result<Vec<f64>, AssociativeError> {
        self.validate_key_slice("q", q)?;
        let q_norm = l2_norm(q);
        if q_norm <= self.cfg.zero_norm_eps {
            return Ok(vec![0.0; self.cfg.d_val]);
        }
        let dk = self.cfg.d_key;
        let mut out = vec![0.0; self.cfg.d_val];
        for (i, out_i) in out.iter_mut().enumerate() {
            *out_i = dot(&self.matrix[i * dk..(i + 1) * dk], q) / q_norm;
        }
        check_finite_slice("read_normalized_output", &out)?;
        Ok(out)
    }

    /// AM3 decoupled read: `g_t * S q` (or normalized when `normalize_query` is true).
    pub fn read_am3_gated(
        &self,
        q: &[f64],
        read_gate: f64,
        normalize_query: bool,
    ) -> Result<Vec<f64>, AssociativeError> {
        check_finite_scalar("read_gate", read_gate)?;
        if !(0.0..=1.0).contains(&read_gate) {
            return Err(AssociativeError::InvalidParameter {
                name: "read_gate",
                value: read_gate,
                constraint: "in [0.0, 1.0]",
            });
        }
        let mut out = if normalize_query {
            self.read_normalized(q)?
        } else {
            self.read_raw(q)?
        };
        for x in &mut out {
            *x *= read_gate;
        }
        Ok(out)
    }

    /// AM0: `S_{t+1} = S_t + beta_t v_t k_t^T`
    pub fn write_am0(
        &mut self,
        k: &[f64],
        v: &[f64],
        beta_t: f64,
    ) -> Result<WriteReport, AssociativeError> {
        self.validate_key_slice("k", k)?;
        self.validate_val_slice("v", v)?;
        check_finite_scalar("beta_t", beta_t)?;
        if beta_t < 0.0 {
            return Err(AssociativeError::InvalidParameter {
                name: "beta_t",
                value: beta_t,
                constraint: ">= 0.0",
            });
        }
        let frob_before = self.frobenius_norm();
        let k_norm = l2_norm(k);
        if k_norm <= self.cfg.zero_norm_eps {
            return self.handle_zero_norm("k", k_norm, frob_before);
        }
        if beta_t == 0.0 {
            self.step_count += 1;
            self.skipped_zero_gate_count += 1;
            return Ok(WriteReport {
                status: WriteStatus::SkippedZeroGate,
                key_l2_norm: k_norm,
                surprise_l2: self.compute_surprise_raw(k, v),
                effective_beta: 0.0,
                effective_eta: 0.0,
                frobenius_norm_before: frob_before,
                frobenius_norm_after: frob_before,
                step_after: self.step_count,
            });
        }

        let surprise_l2 = self.compute_surprise_raw(k, v);
        let dk = self.cfg.d_key;
        self.scratch_matrix.copy_from_slice(&self.matrix);
        for (i, &v_i) in v.iter().enumerate() {
            let row = &mut self.scratch_matrix[i * dk..(i + 1) * dk];
            let coeff = beta_t * v_i;
            for (j, &k_j) in k.iter().enumerate() {
                row[j] += coeff * k_j;
            }
        }
        let frob_after = self.commit_scratch()?;
        self.step_count += 1;
        self.write_count += 1;
        Ok(WriteReport {
            status: WriteStatus::Applied,
            key_l2_norm: k_norm,
            surprise_l2,
            effective_beta: beta_t,
            effective_eta: 0.0,
            frobenius_norm_before: frob_before,
            frobenius_norm_after: frob_after,
            step_after: self.step_count,
        })
    }

    /// AM1: `S_{t+1} = (1 - delta) S_t + beta_t v_t k_t^T`
    pub fn write_am1(
        &mut self,
        k: &[f64],
        v: &[f64],
        delta: f64,
        beta_t: f64,
    ) -> Result<WriteReport, AssociativeError> {
        self.validate_key_slice("k", k)?;
        self.validate_val_slice("v", v)?;
        check_finite_scalar("delta", delta)?;
        check_finite_scalar("beta_t", beta_t)?;
        if !(0.0..=1.0).contains(&delta) {
            return Err(AssociativeError::InvalidParameter {
                name: "delta",
                value: delta,
                constraint: "in [0.0, 1.0]",
            });
        }
        if beta_t < 0.0 {
            return Err(AssociativeError::InvalidParameter {
                name: "beta_t",
                value: beta_t,
                constraint: ">= 0.0",
            });
        }

        let frob_before = self.frobenius_norm();
        let k_norm = l2_norm(k);
        if k_norm <= self.cfg.zero_norm_eps {
            return self.handle_zero_norm("k", k_norm, frob_before);
        }

        let surprise_l2 = self.compute_surprise_raw(k, v);
        let decay = 1.0 - delta;
        let dk = self.cfg.d_key;
        self.scratch_matrix.copy_from_slice(&self.matrix);
        for (i, &v_i) in v.iter().enumerate() {
            let row = &mut self.scratch_matrix[i * dk..(i + 1) * dk];
            let coeff = beta_t * v_i;
            for (j, &k_j) in k.iter().enumerate() {
                row[j] = decay * row[j] + coeff * k_j;
            }
        }
        let frob_after = self.commit_scratch()?;
        self.step_count += 1;
        self.write_count += 1;
        Ok(WriteReport {
            status: WriteStatus::Applied,
            key_l2_norm: k_norm,
            surprise_l2,
            effective_beta: beta_t,
            effective_eta: delta,
            frobenius_norm_before: frob_before,
            frobenius_norm_after: frob_after,
            step_after: self.step_count,
        })
    }

    /// AM1 idle decay step (no write): `S_{t+1} = (1 - delta) S_t`.
    pub fn idle_decay_am1(&mut self, delta: f64) -> Result<f64, AssociativeError> {
        check_finite_scalar("delta", delta)?;
        if !(0.0..=1.0).contains(&delta) {
            return Err(AssociativeError::InvalidParameter {
                name: "delta",
                value: delta,
                constraint: "in [0.0, 1.0]",
            });
        }
        let decay = 1.0 - delta;
        for (dst, &src) in self.scratch_matrix.iter_mut().zip(self.matrix.iter()) {
            *dst = decay * src;
        }
        let frob = self.commit_scratch()?;
        self.step_count += 1;
        Ok(frob)
    }

    /// AM2: `S_{t+1} = S_t + beta_t (v_t - S_t k_hat) k_hat^T` where `k_hat = k / ||k||_2`.
    pub fn write_am2(
        &mut self,
        k: &[f64],
        v: &[f64],
        beta_t: f64,
    ) -> Result<WriteReport, AssociativeError> {
        check_finite_scalar("beta_t", beta_t)?;
        if !(0.0..=2.0).contains(&beta_t) {
            return Err(AssociativeError::InvalidParameter {
                name: "beta_t",
                value: beta_t,
                constraint: "in [0.0, 2.0]",
            });
        }
        self.apply_normalized_delta(k, v, beta_t)
    }

    /// AM3: reliability-gated normalized delta (`beta_eff = beta_t * c_w * r_tw`, surprise != truth).
    pub fn write_am3(
        &mut self,
        k: &[f64],
        v: &[f64],
        gate: Am3WriteGate,
    ) -> Result<WriteReport, AssociativeError> {
        gate.validate()?;
        self.apply_normalized_delta(k, v, gate.effective_beta())
    }

    fn apply_normalized_delta(
        &mut self,
        k: &[f64],
        v: &[f64],
        effective_beta: f64,
    ) -> Result<WriteReport, AssociativeError> {
        self.validate_key_slice("k", k)?;
        self.validate_val_slice("v", v)?;
        let frob_before = self.frobenius_norm();
        let k_norm = l2_norm(k);
        if k_norm <= self.cfg.zero_norm_eps {
            return self.handle_zero_norm("k", k_norm, frob_before);
        }

        let dk = self.cfg.d_key;
        for (dst, &src) in self.scratch_key.iter_mut().zip(k.iter()) {
            *dst = src / k_norm;
        }
        for (i, pred_i) in self.scratch_pred.iter_mut().enumerate() {
            *pred_i = dot(&self.matrix[i * dk..(i + 1) * dk], &self.scratch_key);
        }
        for i in 0..self.cfg.d_val {
            self.scratch_err[i] = v[i] - self.scratch_pred[i];
        }
        let surprise_l2 = l2_norm(&self.scratch_err);

        if effective_beta == 0.0 {
            self.step_count += 1;
            self.skipped_zero_gate_count += 1;
            return Ok(WriteReport {
                status: WriteStatus::SkippedZeroGate,
                key_l2_norm: k_norm,
                surprise_l2,
                effective_beta: 0.0,
                effective_eta: 0.0,
                frobenius_norm_before: frob_before,
                frobenius_norm_after: frob_before,
                step_after: self.step_count,
            });
        }

        self.scratch_matrix.copy_from_slice(&self.matrix);
        for (i, &err_i) in self.scratch_err.iter().enumerate() {
            let row = &mut self.scratch_matrix[i * dk..(i + 1) * dk];
            let coeff = effective_beta * err_i;
            for (j, &k_hat_j) in self.scratch_key.iter().enumerate() {
                row[j] += coeff * k_hat_j;
            }
        }
        let frob_after = self.commit_scratch()?;
        self.step_count += 1;
        self.write_count += 1;
        Ok(WriteReport {
            status: WriteStatus::Applied,
            key_l2_norm: k_norm,
            surprise_l2,
            effective_beta,
            effective_eta: 0.0,
            frobenius_norm_before: frob_before,
            frobenius_norm_after: frob_after,
            step_after: self.step_count,
        })
    }

    /// AM4 step 1: direction-selective symmetric erasure `S_tilde = S_t (I - eta_t k_hat k_hat^T)`.
    pub fn erase_am4(&mut self, k: &[f64], eta_t: f64) -> Result<WriteReport, AssociativeError> {
        self.validate_key_slice("k", k)?;
        check_finite_scalar("eta_t", eta_t)?;
        if !(0.0..=1.0).contains(&eta_t) {
            return Err(AssociativeError::InvalidParameter {
                name: "eta_t",
                value: eta_t,
                constraint: "in [0.0, 1.0]",
            });
        }

        let frob_before = self.frobenius_norm();
        let k_norm = l2_norm(k);
        if k_norm <= self.cfg.zero_norm_eps {
            return self.handle_zero_norm("k", k_norm, frob_before);
        }

        let dk = self.cfg.d_key;
        for (dst, &src) in self.scratch_key.iter_mut().zip(k.iter()) {
            *dst = src / k_norm;
        }
        for (i, pred_i) in self.scratch_pred.iter_mut().enumerate() {
            *pred_i = dot(&self.matrix[i * dk..(i + 1) * dk], &self.scratch_key);
        }
        let erased_proj_l2 = l2_norm(&self.scratch_pred);

        if eta_t == 0.0 {
            self.step_count += 1;
            self.skipped_zero_gate_count += 1;
            return Ok(WriteReport {
                status: WriteStatus::SkippedZeroGate,
                key_l2_norm: k_norm,
                surprise_l2: erased_proj_l2,
                effective_beta: 0.0,
                effective_eta: 0.0,
                frobenius_norm_before: frob_before,
                frobenius_norm_after: frob_before,
                step_after: self.step_count,
            });
        }

        self.scratch_matrix.copy_from_slice(&self.matrix);
        for (i, &p_i) in self.scratch_pred.iter().enumerate() {
            let row = &mut self.scratch_matrix[i * dk..(i + 1) * dk];
            let coeff = eta_t * p_i;
            for (j, &k_hat_j) in self.scratch_key.iter().enumerate() {
                row[j] -= coeff * k_hat_j;
            }
        }
        let frob_after = self.commit_scratch()?;
        self.step_count += 1;
        self.erasure_count += 1;
        Ok(WriteReport {
            status: WriteStatus::Applied,
            key_l2_norm: k_norm,
            surprise_l2: erased_proj_l2,
            effective_beta: 0.0,
            effective_eta: eta_t,
            frobenius_norm_before: frob_before,
            frobenius_norm_after: frob_after,
            step_after: self.step_count,
        })
    }

    /// AM4 step 2: separately authorized outer-product injection `S_{t+1} = S_tilde + gamma_t v_t k_hat^T`.
    pub fn write_authorized_am4(
        &mut self,
        k: &[f64],
        v: &[f64],
        auth: WriteAuthorization,
    ) -> Result<WriteReport, AssociativeError> {
        self.validate_key_slice("k", k)?;
        self.validate_val_slice("v", v)?;
        let gamma_t = match auth {
            WriteAuthorization::Unauthorized => {
                let frob = self.frobenius_norm();
                let k_norm = l2_norm(k);
                self.step_count += 1;
                self.skipped_zero_gate_count += 1;
                return Ok(WriteReport {
                    status: WriteStatus::ErasureOnlyUnauthorizedWrite,
                    key_l2_norm: k_norm,
                    surprise_l2: self.compute_surprise_norm_key(k, k_norm, v),
                    effective_beta: 0.0,
                    effective_eta: 0.0,
                    frobenius_norm_before: frob,
                    frobenius_norm_after: frob,
                    step_after: self.step_count,
                });
            }
            WriteAuthorization::Authorized { gamma_t } => {
                check_finite_scalar("gamma_t", gamma_t)?;
                if !(0.0..=2.0).contains(&gamma_t) {
                    return Err(AssociativeError::InvalidParameter {
                        name: "gamma_t",
                        value: gamma_t,
                        constraint: "in [0.0, 2.0]",
                    });
                }
                gamma_t
            }
        };

        let frob_before = self.frobenius_norm();
        let k_norm = l2_norm(k);
        if k_norm <= self.cfg.zero_norm_eps {
            return self.handle_zero_norm("k", k_norm, frob_before);
        }
        let surprise_l2 = self.compute_surprise_norm_key(k, k_norm, v);
        if gamma_t == 0.0 {
            self.step_count += 1;
            self.skipped_zero_gate_count += 1;
            return Ok(WriteReport {
                status: WriteStatus::SkippedZeroGate,
                key_l2_norm: k_norm,
                surprise_l2,
                effective_beta: 0.0,
                effective_eta: 0.0,
                frobenius_norm_before: frob_before,
                frobenius_norm_after: frob_before,
                step_after: self.step_count,
            });
        }

        let dk = self.cfg.d_key;
        for (dst, &src) in self.scratch_key.iter_mut().zip(k.iter()) {
            *dst = src / k_norm;
        }
        self.scratch_matrix.copy_from_slice(&self.matrix);
        for (i, &v_i) in v.iter().enumerate() {
            let row = &mut self.scratch_matrix[i * dk..(i + 1) * dk];
            let coeff = gamma_t * v_i;
            for (j, &k_hat_j) in self.scratch_key.iter().enumerate() {
                row[j] += coeff * k_hat_j;
            }
        }
        let frob_after = self.commit_scratch()?;
        self.step_count += 1;
        self.write_count += 1;
        Ok(WriteReport {
            status: WriteStatus::Applied,
            key_l2_norm: k_norm,
            surprise_l2,
            effective_beta: gamma_t,
            effective_eta: 0.0,
            frobenius_norm_before: frob_before,
            frobenius_norm_after: frob_after,
            step_after: self.step_count,
        })
    }

    /// AM4 convenience sequence: direction-selective erasure `eta_t` followed by separately authorized write.
    ///
    /// Notice: if `auth` is `WriteAuthorization::Unauthorized`, only erasure is performed (atomic with respect
    /// to invalid inputs!).
    pub fn erase_and_write_am4(
        &mut self,
        k: &[f64],
        v: &[f64],
        eta_t: f64,
        auth: WriteAuthorization,
    ) -> Result<(WriteReport, WriteReport), AssociativeError> {
        // Validate ALL inputs up front so invalid `v` or `gamma_t` cannot leave half-applied erasure!
        self.validate_key_slice("k", k)?;
        self.validate_val_slice("v", v)?;
        check_finite_scalar("eta_t", eta_t)?;
        if !(0.0..=1.0).contains(&eta_t) {
            return Err(AssociativeError::InvalidParameter {
                name: "eta_t",
                value: eta_t,
                constraint: "in [0.0, 1.0]",
            });
        }
        if let WriteAuthorization::Authorized { gamma_t } = auth {
            check_finite_scalar("gamma_t", gamma_t)?;
            if !(0.0..=2.0).contains(&gamma_t) {
                return Err(AssociativeError::InvalidParameter {
                    name: "gamma_t",
                    value: gamma_t,
                    constraint: "in [0.0, 2.0]",
                });
            }
        }
        let erase_report = self.erase_am4(k, eta_t)?;
        let write_report = self.write_authorized_am4(k, v, auth)?;
        Ok((erase_report, write_report))
    }

    /// Quantized payload snapshot (`F64`, `F32`, `QuantizedI16`, `QuantizedI8`).
    pub fn to_quantized_payload(
        &self,
        encoding: PayloadEncoding,
    ) -> Result<QuantizedMatrixPayload, String> {
        QuantizedMatrixPayload::from_f64_matrix(
            &self.matrix,
            self.cfg.d_val,
            self.cfg.d_key,
            encoding,
        )
    }

    /// Exact physical byte ledger for this register plus external encoder/dict/provenance buffers.
    pub fn ledger(
        &self,
        label: impl Into<String>,
        payload_encoding: PayloadEncoding,
        key_value_buffer_bytes: usize,
        projection_encoder_table_bytes: usize,
        auxiliary_lookup_dict_bytes: usize,
        provenance_metadata_bytes: usize,
    ) -> AssociativeMemoryLedger {
        let scratch_state_bytes = (self.scratch_key.len()
            + self.scratch_pred.len()
            + self.scratch_err.len())
            * std::mem::size_of::<f64>();
        AssociativeMemoryLedger::new(
            label,
            self.cfg.d_key,
            self.cfg.d_val,
            payload_encoding,
            key_value_buffer_bytes,
            projection_encoder_table_bytes,
            auxiliary_lookup_dict_bytes,
            scratch_state_bytes,
            provenance_metadata_bytes,
        )
    }

    fn validate_key_slice(&self, field: &'static str, s: &[f64]) -> Result<(), AssociativeError> {
        if s.len() != self.cfg.d_key {
            return Err(AssociativeError::DimensionMismatch {
                field,
                expected: self.cfg.d_key,
                actual: s.len(),
            });
        }
        check_finite_slice(field, s)
    }

    fn validate_val_slice(&self, field: &'static str, s: &[f64]) -> Result<(), AssociativeError> {
        if s.len() != self.cfg.d_val {
            return Err(AssociativeError::DimensionMismatch {
                field,
                expected: self.cfg.d_val,
                actual: s.len(),
            });
        }
        check_finite_slice(field, s)
    }

    fn handle_zero_norm(
        &mut self,
        field: &'static str,
        k_norm: f64,
        frob_before: f64,
    ) -> Result<WriteReport, AssociativeError> {
        match self.cfg.zero_norm_policy {
            ZeroNormPolicy::RejectError => Err(AssociativeError::ZeroNormKey {
                field,
                norm: k_norm,
                eps: self.cfg.zero_norm_eps,
            }),
            ZeroNormPolicy::SkipNoOp => {
                self.skipped_zero_norm_count += 1;
                Ok(WriteReport {
                    status: WriteStatus::SkippedZeroNormKey,
                    key_l2_norm: k_norm,
                    surprise_l2: 0.0,
                    effective_beta: 0.0,
                    effective_eta: 0.0,
                    frobenius_norm_before: frob_before,
                    frobenius_norm_after: frob_before,
                    step_after: self.step_count,
                })
            }
        }
    }

    fn commit_scratch(&mut self) -> Result<f64, AssociativeError> {
        let mut sq = 0.0f64;
        for &x in &self.scratch_matrix {
            if !x.is_finite() {
                return Err(AssociativeError::OverflowOrNormBoundExceeded {
                    frobenius_norm: x,
                    max_frobenius_norm: self.cfg.max_frobenius_norm,
                });
            }
            sq += x * x;
        }
        let frob = sq.sqrt();
        if !frob.is_finite() {
            return Err(AssociativeError::OverflowOrNormBoundExceeded {
                frobenius_norm: frob,
                max_frobenius_norm: self.cfg.max_frobenius_norm,
            });
        }
        if let Some(limit) = self.cfg.max_frobenius_norm {
            if frob > limit {
                return Err(AssociativeError::OverflowOrNormBoundExceeded {
                    frobenius_norm: frob,
                    max_frobenius_norm: Some(limit),
                });
            }
        }
        self.matrix.copy_from_slice(&self.scratch_matrix);
        Ok(frob)
    }

    fn compute_surprise_raw(&self, k: &[f64], v: &[f64]) -> f64 {
        let dk = self.cfg.d_key;
        let mut sq = 0.0f64;
        for (i, &v_i) in v.iter().enumerate() {
            let pred = dot(&self.matrix[i * dk..(i + 1) * dk], k);
            let d = v_i - pred;
            sq += d * d;
        }
        sq.sqrt()
    }

    fn compute_surprise_norm_key(&self, k: &[f64], k_norm: f64, v: &[f64]) -> f64 {
        if k_norm <= self.cfg.zero_norm_eps {
            return l2_norm(v);
        }
        let dk = self.cfg.d_key;
        let mut sq = 0.0f64;
        for (i, &v_i) in v.iter().enumerate() {
            let pred = dot(&self.matrix[i * dk..(i + 1) * dk], k) / k_norm;
            let d = v_i - pred;
            sq += d * d;
        }
        sq.sqrt()
    }
}

/// Scope identifier for AM5 scope-conditioned associative resets.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum ScopeId {
    Global,
    Document(u64),
    Section { doc_id: u64, section_id: u32 },
    Regime(u32),
}

/// AM5 scope-conditioned reset telemetry.
#[derive(Clone, Debug, PartialEq)]
pub struct ScopeResetReport {
    pub scope: ScopeId,
    pub existed_before: bool,
    pub frobenius_before: f64,
    pub frobenius_after: f64,
    pub reset_count_total: u64,
}

/// AM5 scope-conditioned associative register bank.
///
/// Isolates distinct scopes into disjoint sub-registers so resetting or dropping one scope
/// leaves all other scopes bitwise invariant (`WB-NC38`).
#[derive(Clone, Debug)]
pub struct Am5ScopedBank {
    cfg: AssociativeConfig,
    scopes: BTreeMap<ScopeId, AssociativeRegister>,
    active_scope: ScopeId,
    reset_count: u64,
}

impl Am5ScopedBank {
    pub fn new(cfg: AssociativeConfig, initial_scope: ScopeId) -> Result<Self, AssociativeError> {
        cfg.validate()?;
        let mut scopes = BTreeMap::new();
        scopes.insert(initial_scope, AssociativeRegister::new(cfg)?);
        Ok(Self {
            cfg,
            scopes,
            active_scope: initial_scope,
            reset_count: 0,
        })
    }

    pub fn active_scope(&self) -> ScopeId {
        self.active_scope
    }

    pub fn reset_count(&self) -> u64 {
        self.reset_count
    }

    pub fn scope_count(&self) -> usize {
        self.scopes.len()
    }

    /// Switches active scope; optionally resets the previous or target scope cleanly.
    pub fn transition_scope(
        &mut self,
        next_scope: ScopeId,
        reset_previous: bool,
        reset_target: bool,
    ) -> Result<Option<ScopeResetReport>, AssociativeError> {
        let mut report = None;
        if reset_previous && self.active_scope != next_scope {
            report = Some(self.reset_scope(self.active_scope)?);
        }
        if !self.scopes.contains_key(&next_scope) {
            self.scopes
                .insert(next_scope, AssociativeRegister::new(self.cfg)?);
        } else if reset_target {
            report = Some(self.reset_scope(next_scope)?);
        }
        self.active_scope = next_scope;
        Ok(report)
    }

    /// Resets ONLY `scope` to exact zero state; other scopes remain bitwise identical.
    pub fn reset_scope(&mut self, scope: ScopeId) -> Result<ScopeResetReport, AssociativeError> {
        self.reset_count += 1;
        if let Some(reg) = self.scopes.get_mut(&scope) {
            let frob_before = reg.frobenius_norm();
            reg.reset();
            Ok(ScopeResetReport {
                scope,
                existed_before: true,
                frobenius_before: frob_before,
                frobenius_after: 0.0,
                reset_count_total: self.reset_count,
            })
        } else {
            Ok(ScopeResetReport {
                scope,
                existed_before: false,
                frobenius_before: 0.0,
                frobenius_after: 0.0,
                reset_count_total: self.reset_count,
            })
        }
    }

    pub fn active_register(&self) -> &AssociativeRegister {
        self.scopes
            .get(&self.active_scope)
            .expect("active_scope invariant")
    }

    pub fn active_register_mut(&mut self) -> &mut AssociativeRegister {
        self.scopes
            .get_mut(&self.active_scope)
            .expect("active_scope invariant")
    }

    pub fn register_for(&self, scope: ScopeId) -> Option<&AssociativeRegister> {
        self.scopes.get(&scope)
    }

    pub fn register_for_mut(&mut self, scope: ScopeId) -> Result<&mut AssociativeRegister, AssociativeError> {
        if !self.scopes.contains_key(&scope) {
            self.scopes.insert(scope, AssociativeRegister::new(self.cfg)?);
        }
        Ok(self.scopes.get_mut(&scope).expect("inserted above"))
    }

    pub fn total_ledger(
        &self,
        label: impl Into<String>,
        payload_encoding: PayloadEncoding,
        encoder_bytes: usize,
        dict_bytes: usize,
    ) -> AssociativeMemoryLedger {
        let n_scopes = self.scopes.len();
        let matrix_bytes_total =
            payload_encoding.matrix_bytes(self.cfg.d_val, self.cfg.d_key) * n_scopes;
        let scratch_per_scope = (self.cfg.d_key + 2 * self.cfg.d_val) * std::mem::size_of::<f64>();
        AssociativeMemoryLedger {
            label: label.into(),
            d_key: self.cfg.d_key,
            d_val: self.cfg.d_val,
            payload_encoding,
            matrix_payload_bytes: matrix_bytes_total,
            key_value_buffer_bytes: 0,
            projection_encoder_table_bytes: encoder_bytes,
            auxiliary_lookup_dict_bytes: dict_bytes + n_scopes * std::mem::size_of::<ScopeId>(),
            scratch_state_bytes: scratch_per_scope,
            provenance_metadata_bytes: 64,
        }
    }
}

#[inline]
pub fn check_finite_scalar(field: &'static str, x: f64) -> Result<(), AssociativeError> {
    if !x.is_finite() {
        Err(AssociativeError::NonFiniteInput { field, index: None })
    } else {
        Ok(())
    }
}

#[inline]
pub fn check_finite_slice(field: &'static str, s: &[f64]) -> Result<(), AssociativeError> {
    for (i, &x) in s.iter().enumerate() {
        if !x.is_finite() {
            return Err(AssociativeError::NonFiniteInput {
                field,
                index: Some(i),
            });
        }
    }
    Ok(())
}

#[inline]
pub fn dot(a: &[f64], b: &[f64]) -> f64 {
    debug_assert_eq!(a.len(), b.len());
    let mut s = 0.0f64;
    for i in 0..a.len() {
        s += a[i] * b[i];
    }
    s
}

#[inline]
pub fn l2_norm_sq(x: &[f64]) -> f64 {
    dot(x, x)
}

#[inline]
pub fn l2_norm(x: &[f64]) -> f64 {
    l2_norm_sq(x).sqrt()
}

pub fn normalize_unit(x: &[f64], eps: f64) -> Result<Vec<f64>, AssociativeError> {
    check_finite_slice("vector", x)?;
    let n = l2_norm(x);
    if n <= eps {
        return Err(AssociativeError::ZeroNormKey {
            field: "vector",
            norm: n,
            eps,
        });
    }
    Ok(x.iter().map(|&v| v / n).collect())
}
