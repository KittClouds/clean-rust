//! Small operational projection of the BANK-08 exact rule-acquisition worlds.
//! The runtime-facing route function accepts public task data only.

use bank08_curriculum_factory::{smoke_specs, FactoryError, GeneratedFamily};
use bank08_exact_algebra::{AlgebraError, PredictionCounts, PublicHistory};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct TransitionObservation {
    pub location_feature: u64,
    pub selected_exit: bool,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct RouteQuery {
    pub location_feature: u64,
    pub left_destination: u16,
    pub right_destination: u16,
}

/// Public experience and route tasks. There is no latent rule in this type.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct PublicNavigationTask {
    pub dimension: u8,
    pub transition_history: Vec<TransitionObservation>,
    pub route_queries: Vec<RouteQuery>,
}

/// Evaluator-only truth. Never pass this to `choose_route`.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct EvaluatorTruth {
    pub rule_coefficients: u64,
    pub correct_destinations: Vec<u16>,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct OperationalFamily {
    pub public: PublicNavigationTask,
    pub evaluator: EvaluatorTruth,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum RouteDecision {
    Choose { destination: u16 },
    Unknown { predictions: PredictionCounts },
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum WorldError {
    Algebra(AlgebraError),
    Factory(FactoryError),
    InvalidQueryIndex,
    InvalidTruthIndex,
    DestinationOverflow,
}

impl core::fmt::Display for WorldError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        write!(f, "{self:?}")
    }
}

impl std::error::Error for WorldError {}

impl From<AlgebraError> for WorldError {
    fn from(value: AlgebraError) -> Self {
        Self::Algebra(value)
    }
}

impl From<FactoryError> for WorldError {
    fn from(value: FactoryError) -> Self {
        Self::Factory(value)
    }
}

/// Convert one frozen 08B family into route-choice form without writing rows.
pub fn render_family(family: GeneratedFamily) -> Result<OperationalFamily, WorldError> {
    let GeneratedFamily { public, evaluator } = family;
    let mut transition_history = Vec::with_capacity(public.support.len());
    for example in public.support {
        transition_history.push(TransitionObservation {
            location_feature: example.input,
            selected_exit: example.output,
        });
    }

    let mut route_queries = Vec::with_capacity(public.query_inputs.len());
    let mut correct_destinations = Vec::with_capacity(public.query_inputs.len());
    for (index, (location_feature, correct_exit)) in public
        .query_inputs
        .into_iter()
        .zip(evaluator.query_labels.iter().copied())
        .enumerate()
    {
        let base = u16::try_from(index)
            .ok()
            .and_then(|value| value.checked_mul(2))
            .and_then(|value| value.checked_add(1_000))
            .ok_or(WorldError::DestinationOverflow)?;
        let left_destination = base;
        let right_destination = base.checked_add(1).ok_or(WorldError::DestinationOverflow)?;
        route_queries.push(RouteQuery {
            location_feature,
            left_destination,
            right_destination,
        });
        correct_destinations.push(if correct_exit {
            right_destination
        } else {
            left_destination
        });
    }

    Ok(OperationalFamily {
        public: PublicNavigationTask {
            dimension: public.dimension,
            transition_history,
            route_queries,
        },
        evaluator: EvaluatorTruth {
            rule_coefficients: evaluator.rule_coefficients,
            correct_destinations,
        },
    })
}

/// The decision surface has no evaluator-truth parameter by design.
pub fn choose_route(
    task: &PublicNavigationTask,
    query_index: usize,
) -> Result<RouteDecision, WorldError> {
    let query = task
        .route_queries
        .get(query_index)
        .ok_or(WorldError::InvalidQueryIndex)?;
    let examples = task
        .transition_history
        .iter()
        .map(|observation| bank08_exact_algebra::Example {
            input: observation.location_feature,
            output: observation.selected_exit,
        })
        .collect();
    let history = PublicHistory::new(task.dimension, examples)?;
    let predictions = history.prediction_counts(query.location_feature)?;
    if let Some(selected_exit) = predictions.determined_output() {
        Ok(RouteDecision::Choose {
            destination: if selected_exit {
                query.right_destination
            } else {
                query.left_destination
            },
        })
    } else {
        Ok(RouteDecision::Unknown { predictions })
    }
}

/// Generate and execute only the in-memory operational projection smoke.
pub fn smoke_matrix() -> Result<SmokeSummary, WorldError> {
    let mut summary = SmokeSummary::default();
    for spec in smoke_specs() {
        let family = render_family(bank08_curriculum_factory::generate(spec)?)?;
        summary.families += 1;
        summary.queries += family.public.route_queries.len();
        for (index, expected) in family.evaluator.correct_destinations.iter().enumerate() {
            match choose_route(&family.public, index)? {
                RouteDecision::Choose { destination } => {
                    summary.determined += 1;
                    if destination == *expected {
                        summary.correct += 1;
                    } else {
                        summary.incorrect += 1;
                    }
                }
                RouteDecision::Unknown { .. } => summary.abstained += 1,
            }
        }
    }
    Ok(summary)
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct SmokeSummary {
    pub families: usize,
    pub queries: usize,
    pub determined: usize,
    pub correct: usize,
    pub incorrect: usize,
    pub abstained: usize,
}

impl SmokeSummary {
    pub fn is_consistent(self) -> bool {
        self.queries == self.determined + self.abstained
            && self.determined == self.correct + self.incorrect
    }
}

pub fn empty_public_task(dimension: u8, query: RouteQuery) -> PublicNavigationTask {
    PublicNavigationTask {
        dimension,
        transition_history: Vec::new(),
        route_queries: vec![query],
    }
}
