//! GEN Engineering Flight 04 · GEN-V3-ENTROPY-00 ("ENTROPIC ASCENT").
//!
//! Distributional statistics over posting lists, computed once at index time:
//!
//! * Posting Concentration Information (PCI): for term `t` with support `D_t` (|D_t| = m_t),
//!   occurrence rates `x_{t,d} = f_{t,d} / l_d`, `p = x / X`, `X = sum x`,
//!   `H(t) = ln X - (sum x ln x) / X` and `J(t) = ln m_t - H(t) = KL(p || U_{D_t}) >= 0`.
//!   Normalized `J~ = J / ln N`; multiplier `h = 1 + J~` in `[1, 2]`.
//! * The historical ResoRank statistic (`kittcore::resorank::entropy`, commit c0b59139):
//!   `H_R(t) = - sum_{d in D_t} s ln s`, `s = sigmoid(min(f_{t,d}, 10))`, kept only when
//!   `1e-6 < s < 0.999999`, accumulated in `f32` exactly as upstream (but in deterministic
//!   document order rather than HashMap order).
//!
//! These are corpus-level distributional observables. They are not claims of semantic
//! importance, and PCI is not assumed to be statistically independent of IDF.

/// Arms of the flight (all applied on top of the frozen `V3-AB` parent).
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum EntropyArm {
    /// E1 PCI-C: concentration-weighted scoring coverage `C_PCI` in the accessibility law.
    PciCoverage,
    /// E2 PCI-L: concentration-weighted lexical impacts on the ORIGINAL winning expansions.
    PciLexical,
    /// E3a ADD-UNIT: `S0 + beta * m * C_B`.
    AddUnit,
    /// E3b ADD-MEAN: `S0 + beta * m * mu * C_B` with `mu` frozen before measurement.
    AddMean { mu: f32 },
    /// E4 RESO-ENT: `S0 + beta * C_B * sum_{g in V} E_g` (historical entropy modulation).
    ResoEntropy,
}

impl EntropyArm {
    pub const fn label(self) -> &'static str {
        match self {
            Self::PciCoverage => "E1 PCI-C",
            Self::PciLexical => "E2 PCI-L",
            Self::AddUnit => "E3a ADD-UNIT",
            Self::AddMean { .. } => "E3b ADD-MEAN",
            Self::ResoEntropy => "E4 RESO-ENT",
        }
    }
    pub const fn is_additive(self) -> bool {
        matches!(
            self,
            Self::AddUnit | Self::AddMean { .. } | Self::ResoEntropy
        )
    }
    pub const fn needs_historical_entropy(self) -> bool {
        matches!(self, Self::ResoEntropy)
    }
}

/// Streaming accumulator for one term's posting distribution (deterministic order, f64).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct PostingAccumulator {
    pub support: u32,
    pub total: f64,
    pub sum_x_ln_x: f64,
}

impl PostingAccumulator {
    /// Add one document's (positive) mass `x`. Non-positive or non-finite masses are ignored.
    #[inline]
    pub fn add(&mut self, x: f64) {
        if x > 0.0 && x.is_finite() {
            self.support += 1;
            self.total += x;
            self.sum_x_ln_x += x * x.ln();
        }
    }

    /// Raw (unclamped) `J = ln m - H`, with `H = ln X - sum(x ln x)/X`. `None` when empty.
    pub fn raw_j(&self) -> Option<f64> {
        if self.support == 0 || self.total <= 0.0 {
            return None;
        }
        let h = self.total.ln() - self.sum_x_ln_x / self.total;
        Some((f64::from(self.support)).ln() - h)
    }
}

/// Finalized PCI for one term: raw `J`, the clamped `J`, normalized `J~` and multiplier `h`.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct PciValue {
    pub raw_j: f64,
    pub j: f64,
    pub j_norm: f64,
    pub h: f64,
    /// Raw `J` fell outside `[-tol, ln N + tol]` before clamping (diagnostic, never hidden).
    pub out_of_range: bool,
}

/// Documented numerical tolerance for PCI range checks (natural-log units).
pub const PCI_TOLERANCE: f64 = 1e-9;

/// Finalize PCI. Neutral (`h = 1`) for empty support, `N <= 1`, or a singleton support.
/// The raw value is checked BEFORE clamping into `[0, ln m]`.
pub fn finalize_pci(acc: &PostingAccumulator, n_docs: usize) -> PciValue {
    let Some(raw) = acc.raw_j() else {
        return PciValue {
            h: 1.0,
            ..PciValue::default()
        };
    };
    if n_docs <= 1 {
        return PciValue {
            raw_j: raw,
            h: 1.0,
            ..PciValue::default()
        };
    }
    let ln_n = (n_docs as f64).ln();
    let ln_m = f64::from(acc.support).ln();
    let out_of_range =
        raw < -PCI_TOLERANCE || raw > ln_m + PCI_TOLERANCE || raw > ln_n + PCI_TOLERANCE;
    let j = if acc.support <= 1 {
        0.0
    } else {
        raw.clamp(0.0, ln_m)
    };
    let j_norm = (j / ln_n).clamp(0.0, 1.0);
    PciValue {
        raw_j: raw,
        j,
        j_norm,
        h: 1.0 + j_norm,
        out_of_range,
    }
}

/// Logistic function as in upstream `math::sigmoid` (f32).
#[inline]
pub fn sigmoid_f32(x: f32) -> f32 {
    1.0 / (1.0 + (-x).exp())
}

/// One document's contribution to the historical ResoRank entropy, exactly as upstream:
/// cap total tf at 10, `s = sigmoid(capped)`, add `-s ln s` only when `1e-6 < s < 0.999999`.
#[inline]
pub fn historical_entropy_term(total_tf: u32) -> f32 {
    let capped = total_tf.min(10) as f32;
    let pj = sigmoid_f32(capped);
    if pj > 1e-6 && pj < 0.999999 {
        -pj * pj.ln()
    } else {
        0.0
    }
}

/// Historical entropy over a posting list given each document's total tf (in document order).
pub fn historical_entropy(tfs: impl IntoIterator<Item = u32>) -> f32 {
    let mut raw = 0.0_f32;
    for tf in tfs {
        if tf > 0 {
            raw += historical_entropy_term(tf);
        }
    }
    raw
}

/// `beta = 1 / ln(1 + N)` (upstream `math::calculate_beta`).
#[inline]
pub fn beta(n_docs: usize) -> f64 {
    if n_docs == 0 {
        0.0
    } else {
        1.0 / (1.0 + n_docs as f64).ln()
    }
}

/// Compact per-query entropy observations (separate from the 512-byte `StageTelemetry`).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct EntropyDiagnosticSummary {
    pub visible_groups: u32,
    pub beta: f64,
    /// Sum of normalized historical entropies over visible groups (E4 modulation).
    pub sum_e: f64,
    /// Per-query additive coefficient `kappa` (additive term = kappa * C_B).
    pub additive_coefficient: f64,
    /// Mean and maximum of `additive / S0` over the scored pool.
    pub additive_ratio_mean: f64,
    pub additive_ratio_max: f64,
    pub h_min: f64,
    pub h_max: f64,
    /// Groups whose concentration statistic was unsupported (neutral multiplier applied).
    pub unsupported_groups: u32,
    /// Lexical bound used for the ratio check (PCI-weighted for E2).
    pub lexical_bound: f64,
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pci(masses: &[f64], n: usize) -> PciValue {
        let mut a = PostingAccumulator::default();
        for &x in masses {
            a.add(x);
        }
        finalize_pci(&a, n)
    }

    #[test]
    fn same_df_and_total_but_different_distribution_differ() {
        // 1. identical df (4) and total occurrences (8), different spread.
        let spread = pci(&[2.0, 2.0, 2.0, 2.0], 100);
        let peaked = pci(&[5.0, 1.0, 1.0, 1.0], 100);
        assert!(spread.j.abs() < 1e-12);
        assert!(peaked.j > 0.1, "{peaked:?}");
    }

    #[test]
    fn equal_rates_in_unequal_length_documents_have_zero_rate_pci() {
        // 2. f/l identical (1/10, 2/20, 5/50): rate PCI zero, raw-count PCI positive.
        let rate = pci(&[1.0 / 10.0, 2.0 / 20.0, 5.0 / 50.0], 100);
        let raw = pci(&[1.0, 2.0, 5.0], 100);
        assert!(rate.raw_j.abs() < 1e-12, "{rate:?}");
        assert!(raw.j > 0.0);
    }

    #[test]
    fn singleton_uniform_empty_and_small_corpus_are_neutral() {
        // 3. singleton, 4. uniform, empty, N <= 1.
        assert_eq!(pci(&[7.0], 100).h, 1.0);
        assert!((pci(&[3.0; 9], 100).h - 1.0).abs() < 1e-12);
        assert_eq!(pci(&[], 100).h, 1.0);
        assert_eq!(pci(&[1.0, 5.0], 1).h, 1.0);
    }

    #[test]
    fn concentration_increases_j_at_fixed_support() {
        // 5. monotone in concentration with m fixed.
        let mut last = -1.0;
        for peak in [1.0, 2.0, 4.0, 16.0, 256.0] {
            let v = pci(&[peak, 1.0, 1.0, 1.0], 1000);
            assert!(v.j > last, "peak {peak}: {v:?}");
            assert!((1.0..=2.0).contains(&v.h));
            last = v.j;
        }
        assert!(last <= (4.0_f64).ln() + 1e-12, "J bounded by ln m");
    }

    #[test]
    fn historical_entropy_depends_on_document_frequency_not_specificity() {
        // 8. equal tf = 1 everywhere: H_R grows linearly with df.
        let one = historical_entropy([1]);
        let h10 = historical_entropy(std::iter::repeat_n(1, 10));
        let h100 = historical_entropy(std::iter::repeat_n(1, 100));
        assert!(one > 0.0);
        assert!((h10 / one - 10.0).abs() < 1e-3, "{h10} vs {one}");
        assert!((h100 / one - 100.0).abs() < 1e-2);
        // tf capped at 10: sigmoid(10) = 0.99995 < 0.999999 is still admitted.
        assert!(historical_entropy_term(10) > 0.0);
        assert_eq!(historical_entropy_term(10), historical_entropy_term(500));
        assert_eq!(historical_entropy([0, 0]), 0.0);
    }

    #[test]
    fn beta_matches_upstream_definition() {
        assert!((beta(150) - 1.0 / 151_f64.ln()).abs() < 1e-15);
        assert_eq!(beta(0), 0.0);
    }
}
