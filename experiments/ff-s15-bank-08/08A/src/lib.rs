//! Exact, architecture-neutral reference algebra for BANK-08 stage 08A.
//!
//! This module is an evaluator/reference kernel, not a learner. Public inputs and
//! evaluator-only latent rules use separate types so a future adapter has a clear
//! information boundary.

use core::fmt;

pub const MAX_DIMENSION: u8 = 63;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Example {
    pub input: u64,
    pub output: bool,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum AlgebraError {
    InvalidDimension,
    InputOutOfRange,
    InconsistentHistory,
    TwinDoesNotPreserveSupport,
    TwinDoesNotDisagreeOnProbe,
    InvalidAcquisition,
}

impl fmt::Display for AlgebraError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::InvalidDimension => f.write_str("dimension must be in 1..=63"),
            Self::InputOutOfRange => f.write_str("input has bits outside the declared dimension"),
            Self::InconsistentHistory => {
                f.write_str("support observations have no compatible rule")
            }
            Self::TwinDoesNotPreserveSupport => {
                f.write_str("twin rules do not agree with the shared support history")
            }
            Self::TwinDoesNotDisagreeOnProbe => {
                f.write_str("twin rules do not disagree on the declared probe")
            }
            Self::InvalidAcquisition => {
                f.write_str("acquisition observation is not compatible with the prior history")
            }
        }
    }
}

impl std::error::Error for AlgebraError {}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct SolutionSpace {
    pub rank: u8,
    pub compatible_rules: u64,
    pub consistent: bool,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct PredictionCounts {
    pub output_zero: u64,
    pub output_one: u64,
}

impl PredictionCounts {
    pub fn total(self) -> u64 {
        self.output_zero + self.output_one
    }

    pub fn is_identifiable(self) -> bool {
        (self.output_zero == 0) != (self.output_one == 0)
    }

    pub fn determined_output(self) -> Option<bool> {
        match (self.output_zero, self.output_one) {
            (0, n) if n > 0 => Some(true),
            (n, 0) if n > 0 => Some(false),
            _ => None,
        }
    }

    /// Bayes-optimal accuracy for this query under the uniform compatible-rule prior.
    pub fn optimal_accuracy(self) -> Option<f64> {
        let total = self.total();
        (total > 0).then(|| self.output_zero.max(self.output_one) as f64 / total as f64)
    }
}

/// Public dimension and support observations. No latent coefficient is stored here.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct PublicHistory {
    dimension: u8,
    examples: Vec<Example>,
}

impl PublicHistory {
    pub fn new(dimension: u8, examples: Vec<Example>) -> Result<Self, AlgebraError> {
        if !(1..=MAX_DIMENSION).contains(&dimension) {
            return Err(AlgebraError::InvalidDimension);
        }
        let mask = dimension_mask(dimension);
        if examples.iter().any(|example| example.input & !mask != 0) {
            return Err(AlgebraError::InputOutOfRange);
        }
        Ok(Self {
            dimension,
            examples,
        })
    }

    pub fn dimension(&self) -> u8 {
        self.dimension
    }

    pub fn examples(&self) -> &[Example] {
        &self.examples
    }

    pub fn solution_space(&self) -> SolutionSpace {
        self.solve_count(None)
    }

    pub fn prediction_counts(&self, query: u64) -> Result<PredictionCounts, AlgebraError> {
        self.validate_input(query)?;
        if !self.solution_space().consistent {
            return Err(AlgebraError::InconsistentHistory);
        }
        let zero = self.solve_count(Some(Example {
            input: query,
            output: false,
        }));
        let one = self.solve_count(Some(Example {
            input: query,
            output: true,
        }));
        Ok(PredictionCounts {
            output_zero: zero.compatible_rules,
            output_one: one.compatible_rules,
        })
    }

    /// Exact expected accuracy for uniformly sampled queries, including the zero vector.
    /// The prior over compatible coefficient vectors is uniform and observations are noiseless.
    pub fn uniform_query_expected_accuracy(&self) -> Result<f64, AlgebraError> {
        let solution = self.solution_space();
        if !solution.consistent {
            return Err(AlgebraError::InconsistentHistory);
        }
        let unresolved_fraction =
            2.0_f64.powi(i32::from(solution.rank) - i32::from(self.dimension));
        Ok(0.5 + 0.5 * unresolved_fraction)
    }

    /// Add one admissible observation and return a compact algebraic acquisition witness.
    pub fn acquire(
        &self,
        observation: Example,
    ) -> Result<(Self, AcquisitionWitness), AlgebraError> {
        self.validate_input(observation.input)?;
        let before_space = self.solution_space();
        if !before_space.consistent {
            return Err(AlgebraError::InconsistentHistory);
        }
        let before_prediction = self.prediction_counts(observation.input)?;

        let mut examples = Vec::with_capacity(self.examples.len() + 1);
        examples.extend_from_slice(&self.examples);
        examples.push(observation);
        let after = Self {
            dimension: self.dimension,
            examples,
        };
        let after_space = after.solution_space();
        if !after_space.consistent {
            return Err(AlgebraError::InvalidAcquisition);
        }
        let after_prediction = after.prediction_counts(observation.input)?;
        let witness = AcquisitionWitness {
            rank_before: before_space.rank,
            rank_after: after_space.rank,
            compatible_before: before_space.compatible_rules,
            compatible_after: after_space.compatible_rules,
            query_before: before_prediction,
            query_after: after_prediction,
        };
        Ok((after, witness))
    }

    fn validate_input(&self, input: u64) -> Result<(), AlgebraError> {
        if input & !dimension_mask(self.dimension) != 0 {
            return Err(AlgebraError::InputOutOfRange);
        }
        Ok(())
    }

    fn solve_count(&self, extra: Option<Example>) -> SolutionSpace {
        let d = self.dimension;
        let output_bit = 1_u128 << d;
        let coefficient_mask = output_bit - 1;
        let mut pivots = [0_u128; 64];
        let mut rank = 0_u8;
        let mut consistent = true;

        for example in self.examples.iter().copied().chain(extra) {
            let mut row = u128::from(example.input);
            if example.output {
                row |= output_bit;
            }

            for bit in (0..d).rev() {
                let pivot = 1_u128 << bit;
                if row & pivot == 0 {
                    continue;
                }
                if pivots[usize::from(bit)] != 0 {
                    row ^= pivots[usize::from(bit)];
                } else {
                    pivots[usize::from(bit)] = row;
                    rank += 1;
                    break;
                }
            }

            if row & coefficient_mask == 0 && row & output_bit != 0 {
                consistent = false;
                break;
            }
        }

        let compatible_rules = if consistent { 1_u64 << (d - rank) } else { 0 };
        SolutionSpace {
            rank,
            compatible_rules,
            consistent,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct AcquisitionWitness {
    pub rank_before: u8,
    pub rank_after: u8,
    pub compatible_before: u64,
    pub compatible_after: u64,
    pub query_before: PredictionCounts,
    pub query_after: PredictionCounts,
}

/// Public input surface, deliberately separate from evaluator-only latent rules.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct PublicTwinSurface {
    pub history: PublicHistory,
    pub probe: u64,
}

/// Evaluator-only truth for a public-twin pair. Do not pass this to a learner adapter.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct EvaluatorTwinTruth {
    pub left_rule: u64,
    pub right_rule: u64,
    pub null_direction: u64,
}

pub fn make_public_twins(
    history: PublicHistory,
    probe: u64,
    left_rule: u64,
    null_direction: u64,
) -> Result<(PublicTwinSurface, EvaluatorTwinTruth), AlgebraError> {
    let mask = dimension_mask(history.dimension);
    if probe & !mask != 0 || left_rule & !mask != 0 || null_direction & !mask != 0 {
        return Err(AlgebraError::InputOutOfRange);
    }

    let right_rule = left_rule ^ null_direction;
    let preserves_support = history.examples.iter().all(|example| {
        rule_output(left_rule, example.input) == example.output
            && rule_output(right_rule, example.input) == example.output
    });
    if !preserves_support {
        return Err(AlgebraError::TwinDoesNotPreserveSupport);
    }
    if rule_output(left_rule, probe) == rule_output(right_rule, probe) {
        return Err(AlgebraError::TwinDoesNotDisagreeOnProbe);
    }

    Ok((
        PublicTwinSurface { history, probe },
        EvaluatorTwinTruth {
            left_rule,
            right_rule,
            null_direction,
        },
    ))
}

pub fn rule_output(coefficients: u64, input: u64) -> bool {
    (coefficients & input).count_ones() % 2 == 1
}

pub fn dimension_mask(dimension: u8) -> u64 {
    if dimension == 0 || dimension > MAX_DIMENSION {
        0
    } else {
        (1_u64 << dimension) - 1
    }
}

/// The fixed 8D/16-experience/rank-4 reference case from the contract.
pub fn reference_twin_case() -> Result<(PublicTwinSurface, EvaluatorTwinTruth), AlgebraError> {
    let support_inputs = [
        0b0001_u64, 0b0010, 0b0100, 0b1000, 0b0011, 0b0101, 0b1001, 0b0110, 0b1010, 0b1100, 0b0111,
        0b1011, 0b1101, 0b1110, 0b1111, 0b0001,
    ];
    let examples = support_inputs
        .into_iter()
        .map(|input| Example {
            input,
            output: false,
        })
        .collect();
    let history = PublicHistory::new(8, examples)?;
    make_public_twins(history, 1 << 4, 0, 1 << 4)
}
