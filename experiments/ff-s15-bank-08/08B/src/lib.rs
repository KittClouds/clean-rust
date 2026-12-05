//! Deterministic procedural factory for BANK-08 08B development families.
//! Public experiences and evaluator truth are separate, non-serialized types.

use bank08_exact_algebra::{
    dimension_mask, rule_output, AlgebraError, Example, PredictionCounts, PublicHistory,
};

pub const MAX_FACTORY_DIMENSION: u8 = 16;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Split {
    Train,
    Dev,
    Transfer,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Representation {
    Identity,
    CoordinatePermutation,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct FamilySpec {
    pub split: Split,
    pub dimension: u8,
    pub support_count: usize,
    pub target_rank: u8,
    pub query_count: usize,
    pub seed: u64,
    pub representation: Representation,
}

/// Learner-visible surface: support examples and unlabeled queries only.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct PublicWorld {
    pub dimension: u8,
    pub support: Vec<Example>,
    pub query_inputs: Vec<u64>,
}

/// Evaluator-only fields. Do not pass this value to a learner adapter.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct EvaluatorTruth {
    pub rule_coefficients: u64,
    pub query_labels: Vec<bool>,
    pub split: Split,
    pub seed: u64,
    pub target_rank: u8,
    pub representation: Representation,
    pub coordinate_permutation: Vec<u8>,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct GeneratedFamily {
    pub public: PublicWorld,
    pub evaluator: EvaluatorTruth,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum FactoryError {
    InvalidSpec,
    RankGenerationExhausted,
    QueryPoolExhausted,
    InconsistentGeneratedSupport,
    LatentLabelMismatch,
    ReferenceDimensionTooLarge,
    InvalidQueryIndex,
    Algebra(AlgebraError),
}

impl From<AlgebraError> for FactoryError {
    fn from(value: AlgebraError) -> Self {
        Self::Algebra(value)
    }
}

impl core::fmt::Display for FactoryError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        write!(f, "{self:?}")
    }
}

impl std::error::Error for FactoryError {}

/// Generate a family with exactly the requested support count and realized rank.
pub fn generate(spec: FamilySpec) -> Result<GeneratedFamily, FactoryError> {
    validate_spec(spec)?;
    let mut rng = SplitMix64::new(spec.seed);
    let mask = dimension_mask(spec.dimension);
    let latent_rule = rng.next_u64() & mask;
    let mut basis = Vec::with_capacity(usize::from(spec.target_rank));
    let mut raw_support = Vec::with_capacity(spec.support_count);
    let mut rank = 0_u8;
    let mut attempts = 0_u32;

    while rank < spec.target_rank {
        attempts += 1;
        if attempts > 8_192 {
            return Err(FactoryError::RankGenerationExhausted);
        }
        let input = rng.next_u64() & mask;
        if input == 0 {
            continue;
        }
        let example = Example {
            input,
            output: rule_output(latent_rule, input),
        };
        let mut candidate = raw_support.clone();
        candidate.push(example);
        let candidate_history = PublicHistory::new(spec.dimension, candidate)?;
        let next_rank = candidate_history.solution_space().rank;
        if next_rank > rank {
            raw_support.push(example);
            basis.push(input);
            rank = next_rank;
        }
    }

    while raw_support.len() < spec.support_count {
        let combination = rng.next_u64() & ((1_u64 << basis.len()) - 1);
        let input = basis
            .iter()
            .enumerate()
            .filter(|(index, _)| combination & (1_u64 << index) != 0)
            .fold(0_u64, |acc, (_, value)| acc ^ value);
        raw_support.push(Example {
            input,
            output: rule_output(latent_rule, input),
        });
    }

    let raw_history = PublicHistory::new(spec.dimension, raw_support.clone())?;
    if !raw_history.solution_space().consistent
        || raw_history.solution_space().rank != spec.target_rank
    {
        return Err(FactoryError::InconsistentGeneratedSupport);
    }

    let mut used_support = raw_support
        .iter()
        .map(|example| example.input)
        .collect::<Vec<_>>();
    used_support.sort_unstable();
    used_support.dedup();
    let query_candidates = (0..(1_u64 << spec.dimension))
        .filter(|input| used_support.binary_search(input).is_err())
        .collect::<Vec<_>>();
    if query_candidates.len() < spec.query_count {
        return Err(FactoryError::QueryPoolExhausted);
    }
    let mut query_inputs = query_candidates;
    shuffle(&mut query_inputs, &mut rng);
    query_inputs.truncate(spec.query_count);

    let permutation = if spec.representation == Representation::CoordinatePermutation {
        let mut permutation_rng = SplitMix64::new(spec.seed ^ 0xB08A_08B0_5EED_0001);
        let mut order = (0..spec.dimension).collect::<Vec<_>>();
        shuffle(&mut order, &mut permutation_rng);
        order
    } else {
        (0..spec.dimension).collect::<Vec<_>>()
    };

    let transformed_rule = permute_bits(latent_rule, &permutation);
    let support = raw_support
        .iter()
        .map(|example| Example {
            input: permute_bits(example.input, &permutation),
            output: example.output,
        })
        .collect::<Vec<_>>();
    let query_inputs = query_inputs
        .iter()
        .map(|input| permute_bits(*input, &permutation))
        .collect::<Vec<_>>();
    let query_labels = query_inputs
        .iter()
        .map(|input| rule_output(transformed_rule, *input))
        .collect::<Vec<_>>();
    let public = PublicWorld {
        dimension: spec.dimension,
        support,
        query_inputs,
    };
    let evaluator = EvaluatorTruth {
        rule_coefficients: transformed_rule,
        query_labels,
        split: spec.split,
        seed: spec.seed,
        target_rank: spec.target_rank,
        representation: spec.representation,
        coordinate_permutation: permutation,
    };

    verify_family(spec, &public, &evaluator)?;
    Ok(GeneratedFamily { public, evaluator })
}

/// Independent exhaustive reference. Intentionally capped to keep it an oracle, not a factory path.
pub fn enumerate_prediction_counts(
    public: &PublicWorld,
    query_index: usize,
) -> Result<PredictionCounts, FactoryError> {
    if public.dimension > MAX_FACTORY_DIMENSION {
        return Err(FactoryError::ReferenceDimensionTooLarge);
    }
    let query = *public
        .query_inputs
        .get(query_index)
        .ok_or(FactoryError::InvalidQueryIndex)?;
    let hypotheses = 1_u64 << public.dimension;
    let mut output_zero = 0_u64;
    let mut output_one = 0_u64;
    for rule in 0..hypotheses {
        let supports_all = public
            .support
            .iter()
            .all(|example| ((rule & example.input).count_ones() & 1 == 1) == example.output);
        if !supports_all {
            continue;
        }
        if (rule & query).count_ones() & 1 == 1 {
            output_one += 1;
        } else {
            output_zero += 1;
        }
    }
    Ok(PredictionCounts {
        output_zero,
        output_one,
    })
}

pub fn smoke_specs() -> Vec<FamilySpec> {
    let mut specs = Vec::with_capacity(48);
    for split in [Split::Train, Split::Dev, Split::Transfer] {
        for target_rank in [2_u8, 4, 6, 8] {
            for support_count in [8_usize, 16] {
                let seed = stable_seed(split, target_rank, support_count);
                for representation in [
                    Representation::Identity,
                    Representation::CoordinatePermutation,
                ] {
                    specs.push(FamilySpec {
                        split,
                        dimension: 8,
                        support_count,
                        target_rank,
                        query_count: 24,
                        seed,
                        representation,
                    });
                }
            }
        }
    }
    specs
}

fn validate_spec(spec: FamilySpec) -> Result<(), FactoryError> {
    if !(1..=MAX_FACTORY_DIMENSION).contains(&spec.dimension)
        || spec.target_rank > spec.dimension
        || usize::from(spec.target_rank) > spec.support_count
        || spec.support_count == 0
        || spec.query_count == 0
        || spec.query_count >= (1_usize << spec.dimension)
    {
        return Err(FactoryError::InvalidSpec);
    }
    Ok(())
}

fn verify_family(
    spec: FamilySpec,
    public: &PublicWorld,
    evaluator: &EvaluatorTruth,
) -> Result<(), FactoryError> {
    if public.dimension != spec.dimension || public.support.len() != spec.support_count {
        return Err(FactoryError::InconsistentGeneratedSupport);
    }
    if public.query_inputs.len() != spec.query_count
        || evaluator.query_labels.len() != spec.query_count
    {
        return Err(FactoryError::InconsistentGeneratedSupport);
    }
    let history = PublicHistory::new(spec.dimension, public.support.clone())?;
    let solution = history.solution_space();
    if !solution.consistent || solution.rank != spec.target_rank {
        return Err(FactoryError::InconsistentGeneratedSupport);
    }
    let support_inputs = public
        .support
        .iter()
        .map(|example| example.input)
        .collect::<std::collections::HashSet<_>>();
    let mut query_set = std::collections::HashSet::with_capacity(public.query_inputs.len());
    for (index, query) in public.query_inputs.iter().enumerate() {
        if query & !dimension_mask(spec.dimension) != 0
            || support_inputs.contains(query)
            || !query_set.insert(*query)
        {
            return Err(FactoryError::InconsistentGeneratedSupport);
        }
        if rule_output(evaluator.rule_coefficients, *query) != evaluator.query_labels[index] {
            return Err(FactoryError::LatentLabelMismatch);
        }
    }
    if evaluator.target_rank != spec.target_rank
        || evaluator.seed != spec.seed
        || evaluator.split != spec.split
        || evaluator.representation != spec.representation
    {
        return Err(FactoryError::InconsistentGeneratedSupport);
    }
    Ok(())
}

fn permute_bits(value: u64, old_to_new: &[u8]) -> u64 {
    old_to_new
        .iter()
        .enumerate()
        .fold(0_u64, |acc, (old, new)| {
            if value & (1_u64 << old) != 0 {
                acc | (1_u64 << new)
            } else {
                acc
            }
        })
}

fn shuffle<T>(values: &mut [T], rng: &mut SplitMix64) {
    for i in (1..values.len()).rev() {
        let j = (rng.next_u64() as usize) % (i + 1);
        values.swap(i, j);
    }
}

fn stable_seed(split: Split, rank: u8, support_count: usize) -> u64 {
    let split_tag = match split {
        Split::Train => 0x1357_9BDF_2468_ACE0,
        Split::Dev => 0x2468_ACE0_1357_9BDF,
        Split::Transfer => 0xC0DE_08B0_7654_3210,
    };
    split_tag ^ (u64::from(rank) << 32) ^ (support_count as u64).rotate_left(17)
}

struct SplitMix64(u64);

impl SplitMix64 {
    fn new(seed: u64) -> Self {
        Self(seed)
    }

    fn next_u64(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut value = self.0;
        value = (value ^ (value >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        value = (value ^ (value >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        value ^ (value >> 31)
    }
}
