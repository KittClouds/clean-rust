//! AM6: Exact witness register + associative residual field combiner interface
//! for downstream natural integration (post WB-G9).

use crate::associative_register::ledger::{AssociativeMemoryLedger, PayloadEncoding};
use crate::associative_register::operators::{
    check_finite_scalar, check_finite_slice, l2_norm, Am5ScopedBank, AssociativeError,
    AssociativeRegister,
};

/// Channel layout for mapping an associative residual vector onto frozen recognition logits.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ResidualChannelLayout {
    /// `d_val == 4`: residual maps directly to `z_t[0..4]`.
    TypesOnly4,
    /// `d_val == 5`: `[dz_e, dz_t0, dz_t1, dz_t2, dz_t3]`.
    AdmAndTypes5,
    /// `d_val == 6`: `[dz_e, dz_t0, dz_t1, dz_t2, dz_t3, dz_u]`.
    AllHeads6,
}

impl ResidualChannelLayout {
    pub fn expected_dim(self) -> usize {
        match self {
            Self::TypesOnly4 => 4,
            Self::AdmAndTypes5 => 5,
            Self::AllHeads6 => 6,
        }
    }
}

/// Exact register signal supplied by the target-blind exact witness register & frozen heads.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ExactRegisterSignal {
    pub exact_z_e: f64,
    pub exact_z_t: [f64; 4],
    pub exact_z_u: f64,
    /// True when the exact discourse witness register has an authoritative exact match.
    pub exact_witness_hit: bool,
    /// Exact witness authority weight in `[0.0, 1.0]`.
    pub exact_authority_weight: f64,
}

impl ExactRegisterSignal {
    pub fn validate(&self) -> Result<(), AssociativeError> {
        check_finite_scalar("exact_z_e", self.exact_z_e)?;
        check_finite_slice("exact_z_t", &self.exact_z_t)?;
        check_finite_scalar("exact_z_u", self.exact_z_u)?;
        check_finite_scalar("exact_authority_weight", self.exact_authority_weight)?;
        if !(0.0..=1.0).contains(&self.exact_authority_weight) {
            return Err(AssociativeError::InvalidParameter {
                name: "exact_authority_weight",
                value: self.exact_authority_weight,
                constraint: "in [0.0, 1.0]",
            });
        }
        Ok(())
    }
}

/// Trait implemented by exact witness registers / exact head evaluators for AM6 composition.
pub trait ExactRegisterSource {
    fn query_exact_signal(&self, surface_key: u64) -> ExactRegisterSignal;
}

/// Trait implemented by associative memory fields feeding AM6 residual logits.
pub trait AssociativeResidualField {
    fn d_key(&self) -> usize;
    fn d_val(&self) -> usize;
    fn read_residual(&self, query: &[f64]) -> Result<Vec<f64>, AssociativeError>;
    fn matrix_frobenius_norm(&self) -> f64;
    fn ledger_summary(&self, label: &str, encoding: PayloadEncoding) -> AssociativeMemoryLedger;
}

impl AssociativeResidualField for AssociativeRegister {
    fn d_key(&self) -> usize {
        AssociativeRegister::d_key(self)
    }

    fn d_val(&self) -> usize {
        AssociativeRegister::d_val(self)
    }

    fn read_residual(&self, query: &[f64]) -> Result<Vec<f64>, AssociativeError> {
        self.read_normalized(query)
    }

    fn matrix_frobenius_norm(&self) -> f64 {
        self.frobenius_norm()
    }

    fn ledger_summary(&self, label: &str, encoding: PayloadEncoding) -> AssociativeMemoryLedger {
        self.ledger(label, encoding, 0, 0, 0, 64)
    }
}

impl AssociativeResidualField for Am5ScopedBank {
    fn d_key(&self) -> usize {
        self.active_register().d_key()
    }

    fn d_val(&self) -> usize {
        self.active_register().d_val()
    }

    fn read_residual(&self, query: &[f64]) -> Result<Vec<f64>, AssociativeError> {
        self.active_register().read_normalized(query)
    }

    fn matrix_frobenius_norm(&self) -> f64 {
        self.active_register().frobenius_norm()
    }

    fn ledger_summary(&self, label: &str, encoding: PayloadEncoding) -> AssociativeMemoryLedger {
        self.total_ledger(label, encoding, 0, 0)
    }
}

/// Gating and precedence policy for combining Exact + Associative residual logits.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Am6CombinationPolicy {
    pub layout: ResidualChannelLayout,
    /// Global residual multiplier `alpha >= 0.0`.
    pub residual_scale: f64,
    /// Dynamic read gate `g_t in [0.0, 1.0]`.
    pub read_gate: f64,
    /// When true, an authoritative exact witness hit suppresses associative residual (`exact precedence`).
    pub suppress_residual_on_exact_hit: bool,
    /// Optional L2 norm clamp on the scaled associative residual vector.
    pub max_residual_l2: Option<f64>,
}

impl Am6CombinationPolicy {
    pub fn validate(&self) -> Result<(), AssociativeError> {
        check_finite_scalar("residual_scale", self.residual_scale)?;
        check_finite_scalar("read_gate", self.read_gate)?;
        if self.residual_scale < 0.0 {
            return Err(AssociativeError::InvalidParameter {
                name: "residual_scale",
                value: self.residual_scale,
                constraint: ">= 0.0",
            });
        }
        if !(0.0..=1.0).contains(&self.read_gate) {
            return Err(AssociativeError::InvalidParameter {
                name: "read_gate",
                value: self.read_gate,
                constraint: "in [0.0, 1.0]",
            });
        }
        if let Some(m) = self.max_residual_l2 {
            check_finite_scalar("max_residual_l2", m)?;
            if m < 0.0 {
                return Err(AssociativeError::InvalidParameter {
                    name: "max_residual_l2",
                    value: m,
                    constraint: ">= 0.0",
                });
            }
        }
        Ok(())
    }
}

/// Output logits and audit flags produced by `Am6ExactPlusAssociativeCombiner`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Am6CombinedLogits {
    pub z_e: f64,
    pub z_t: [f64; 4],
    pub z_u: f64,
    pub applied_residual_6: [f64; 6],
    pub suppressed_by_exact: bool,
    pub clamped: bool,
}

/// AM6 Exact + Associative Residual Field combiner.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Am6ExactPlusAssociativeCombiner {
    pub policy: Am6CombinationPolicy,
}

impl Am6ExactPlusAssociativeCombiner {
    pub fn new(policy: Am6CombinationPolicy) -> Result<Self, AssociativeError> {
        policy.validate()?;
        Ok(Self { policy })
    }

    /// Reads the associative residual field for `query` and combines with `exact`.
    pub fn combine_with_query<F: AssociativeResidualField + ?Sized>(
        &self,
        exact: &ExactRegisterSignal,
        field: &F,
        query: &[f64],
    ) -> Result<Am6CombinedLogits, AssociativeError> {
        exact.validate()?;
        let raw = field.read_residual(query)?;
        self.combine_logits(exact, &raw)
    }

    /// Combines pre-read associative residual vector with exact logits cleanly.
    pub fn combine_logits(
        &self,
        exact: &ExactRegisterSignal,
        raw_residual: &[f64],
    ) -> Result<Am6CombinedLogits, AssociativeError> {
        exact.validate()?;
        self.policy.validate()?;
        let expected_dim = self.policy.layout.expected_dim();
        if raw_residual.len() != expected_dim {
            return Err(AssociativeError::DimensionMismatch {
                field: "raw_residual",
                expected: expected_dim,
                actual: raw_residual.len(),
            });
        }
        check_finite_slice("raw_residual", raw_residual)?;

        let suppressed_by_exact =
            self.policy.suppress_residual_on_exact_hit && exact.exact_witness_hit;
        let effective_gain = if suppressed_by_exact {
            0.0
        } else {
            self.policy.residual_scale
                * self.policy.read_gate
                * (1.0 - exact.exact_authority_weight * if exact.exact_witness_hit { 1.0 } else { 0.0 })
        };

        let mut scaled = vec![0.0f64; expected_dim];
        for (dst, &r) in scaled.iter_mut().zip(raw_residual.iter()) {
            *dst = r * effective_gain;
        }

        let mut clamped = false;
        if let Some(max_l2) = self.policy.max_residual_l2 {
            let n = l2_norm(&scaled);
            if n > max_l2 && n > 0.0 {
                let s = max_l2 / n;
                for x in &mut scaled {
                    *x *= s;
                }
                clamped = true;
            }
        }

        let mut res6 = [0.0f64; 6];
        match self.policy.layout {
            ResidualChannelLayout::TypesOnly4 => {
                res6[1..5].copy_from_slice(&scaled[..4]);
            }
            ResidualChannelLayout::AdmAndTypes5 => {
                res6[..5].copy_from_slice(&scaled[..5]);
            }
            ResidualChannelLayout::AllHeads6 => {
                res6.copy_from_slice(&scaled[..6]);
            }
        }

        let z_e = exact.exact_z_e + res6[0];
        let z_t = [
            exact.exact_z_t[0] + res6[1],
            exact.exact_z_t[1] + res6[2],
            exact.exact_z_t[2] + res6[3],
            exact.exact_z_t[3] + res6[4],
        ];
        let z_u = exact.exact_z_u + res6[5];

        check_finite_scalar("combined_z_e", z_e)?;
        check_finite_slice("combined_z_t", &z_t)?;
        check_finite_scalar("combined_z_u", z_u)?;

        Ok(Am6CombinedLogits {
            z_e,
            z_t,
            z_u,
            applied_residual_6: res6,
            suppressed_by_exact,
            clamped,
        })
    }
}
