use anyhow::{Result, bail};

/// Composable sufficient intermediate representation of a context-partitioned attention state:
/// `A_j = (m_j, l_j, u_j)` where `m_j = max s_i`, `l_j = sum exp(s_i - m_j)`, `u_j = sum exp(s_i - m_j) v_i`.
///
/// Forms an associative, commutative reduction monoid over exact real arithmetic with identity
/// `E = (-inf, 0.0, 0)`. Empty partitions and non-finite inputs are handled explicitly.
#[derive(Clone, Debug, PartialEq)]
pub struct AttentionState<const D: usize> {
    pub max_score: f32,
    pub normalizer: f32,
    pub numerator: [f32; D],
}

impl<const D: usize> AttentionState<D> {
    /// Identity element `E = (-inf, 0, 0)` (MI-07).
    pub fn empty() -> Self {
        Self {
            max_score: f32::NEG_INFINITY,
            normalizer: 0.0,
            numerator: [0.0; D],
        }
    }

    pub fn is_empty(&self) -> bool {
        self.normalizer == 0.0
    }

    pub fn validate(&self) -> Result<()> {
        if self.normalizer == 0.0 && self.max_score == f32::NEG_INFINITY {
            return Ok(());
        }
        if !self.max_score.is_finite() || !self.normalizer.is_finite() || self.normalizer < 0.0 {
            bail!(
                "invalid AttentionState: max_score={}, normalizer={}",
                self.max_score,
                self.normalizer
            );
        }
        if self.numerator.iter().any(|v| !v.is_finite()) {
            bail!("non-finite numerator component in AttentionState");
        }
        Ok(())
    }

    /// Accumulates one valid `(score, value)` token into this partition state using online log-sum-exp rescaling.
    pub fn accumulate(&mut self, score: f32, value: &[f32; D]) -> Result<()> {
        if !score.is_finite() {
            bail!("non-finite attention score: {score}");
        }
        if value.iter().any(|v| !v.is_finite()) {
            bail!("non-finite value element in AttentionState::accumulate");
        }
        if self.is_empty() {
            self.max_score = score;
            self.normalizer = 1.0;
            self.numerator = *value;
            return Ok(());
        }
        let m_new = self.max_score.max(score);
        let alpha = (self.max_score - m_new).exp();
        let w = (score - m_new).exp();
        self.normalizer = self.normalizer * alpha + w;
        for (dst, &v) in self.numerator.iter_mut().zip(value.iter()) {
            *dst = (*dst) * alpha + w * v;
        }
        self.max_score = m_new;
        Ok(())
    }

    /// Accumulates a slice of `(scores, values, mask)` honoring MI-02 (`!mask[i]` contributes nothing).
    pub fn accumulate_masked_slice(
        scores: &[f32],
        values: &[[f32; D]],
        mask: &[bool],
    ) -> Result<Self> {
        if scores.len() != values.len() || scores.len() != mask.len() {
            bail!(
                "slice length mismatch: scores={}, values={}, mask={}",
                scores.len(),
                values.len(),
                mask.len()
            );
        }
        let mut st = Self::empty();
        for ((&s, v), &m) in scores.iter().zip(values.iter()).zip(mask.iter()) {
            if m {
                st.accumulate(s, v)?;
            }
        }
        Ok(st)
    }

    /// Associative monoid composition `self (+) rhs` with explicit identity handling (no `-inf - (-inf)` NaNs).
    pub fn merge(&self, rhs: &Self) -> Result<Self> {
        self.validate()?;
        rhs.validate()?;
        if self.is_empty() {
            return Ok(rhs.clone());
        }
        if rhs.is_empty() {
            return Ok(self.clone());
        }
        let m = self.max_score.max(rhs.max_score);
        let a = (self.max_score - m).exp();
        let b = (rhs.max_score - m).exp();
        let numerator = std::array::from_fn(|i| a * self.numerator[i] + b * rhs.numerator[i]);
        Ok(Self {
            max_score: m,
            normalizer: a * self.normalizer + b * rhs.normalizer,
            numerator,
        })
    }

    /// Deterministic sequential left-fold merge.
    pub fn reduce_sequential(states: &[Self]) -> Result<Self> {
        let mut acc = Self::empty();
        for s in states {
            acc = acc.merge(s)?;
        }
        Ok(acc)
    }

    /// Deterministic pairwise balanced binary-tree merge.
    pub fn reduce_balanced(states: &[Self]) -> Result<Self> {
        if states.is_empty() {
            return Ok(Self::empty());
        }
        for s in states {
            s.validate()?;
        }
        let mut cur: Vec<Self> = states.to_vec();
        while cur.len() > 1 {
            let mut next = Vec::with_capacity(cur.len().div_ceil(2));
            for pair in cur.chunks(2) {
                if pair.len() == 2 {
                    next.push(pair[0].merge(&pair[1])?);
                } else {
                    next.push(pair[0].clone());
                }
            }
            cur = next;
        }
        Ok(cur.into_iter().next().unwrap())
    }

    /// Finalizes `u / l`. Returns `Ok(None)` cleanly for empty / fully masked queries.
    pub fn finalize(&self) -> Result<Option<[f32; D]>> {
        self.validate()?;
        if self.normalizer <= 0.0 {
            return Ok(None);
        }
        let inv = 1.0f32 / self.normalizer;
        Ok(Some(std::array::from_fn(|i| self.numerator[i] * inv)))
    }

    /// Finalizes and applies Bonsai sigmoid gate strictly AFTER merging (MI-08):
    /// `(u / l) * sigmoid(gate)` (returns zeros if query was completely masked).
    pub fn finalize_gated(&self, gate: &[f32; D]) -> Result<[f32; D]> {
        if gate.iter().any(|g| !g.is_finite()) {
            bail!("non-finite gate value");
        }
        let Some(normed) = self.finalize()? else {
            return Ok([0.0; D]);
        };
        Ok(std::array::from_fn(|i| {
            let sig = 1.0f32 / (1.0f32 + (-gate[i]).exp());
            normed[i] * sig
        }))
    }
}

/// Independent high-precision FP64 reference stable softmax across the entire masked sequence.
pub fn attention_reference_fp64<const D: usize>(
    scores: &[f32],
    values: &[[f32; D]],
    mask: &[bool],
) -> Result<Option<[f64; D]>> {
    if scores.len() != values.len() || scores.len() != mask.len() {
        bail!("reference slice mismatch");
    }
    let mut mmax = f64::NEG_INFINITY;
    let mut any = false;
    for (&s, &m) in scores.iter().zip(mask.iter()) {
        if m {
            if !s.is_finite() {
                bail!("non-finite score in FP64 reference");
            }
            mmax = mmax.max(s as f64);
            any = true;
        }
    }
    if !any {
        return Ok(None);
    }
    let mut l_sum = 0.0f64;
    let mut u_sum = [0.0f64; D];
    for ((&s, v), &m) in scores.iter().zip(values.iter()).zip(mask.iter()) {
        if m {
            let w = ((s as f64) - mmax).exp();
            l_sum += w;
            for (dst, &val) in u_sum.iter_mut().zip(v.iter()) {
                if !val.is_finite() {
                    bail!("non-finite value in FP64 reference");
                }
                *dst += w * (val as f64);
            }
        }
    }
    if l_sum <= 0.0 {
        return Ok(None);
    }
    Ok(Some(std::array::from_fn(|i| u_sum[i] / l_sum)))
}
