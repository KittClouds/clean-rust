//! Minimal architecture-neutral task/response contract and in-process harness.

use bank08_exact_algebra::{AlgebraError, Example, PublicHistory};
use std::time::Instant;

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct TaskPacket {
    pub task_id: u128,
    pub dimension: u8,
    pub support: Vec<Example>,
    pub queries: Vec<u64>,
}

/// Host-only evaluator type; this value is never an argument to Participant::run.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct EvaluatorTruth {
    pub task_id: u128,
    pub labels: Vec<bool>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Prediction {
    Output(bool),
    Unknown,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct ResponsePacket {
    pub task_id: u128,
    pub predictions: Vec<Prediction>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct ParticipantIdentity {
    pub participant_id: u128,
    pub build_id: u128,
}

pub trait Participant {
    fn identity(&self) -> ParticipantIdentity;
    fn run(&mut self, task: &TaskPacket) -> Result<ResponsePacket, ParticipantError>;
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum ParticipantError {
    InputInvalid,
    InternalFailure,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum NotMeasured {
    NoHostAllocatorInstrumentation,
    NoPeakMemoryInstrumentation,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct ResourceReceipt {
    pub elapsed_call_nanos: u128,
    pub allocation_count: Result<u64, NotMeasured>,
    pub peak_memory_bytes: Result<u64, NotMeasured>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct RunReceipt {
    pub task_id: u128,
    pub participant: ParticipantIdentity,
    pub query_count: usize,
    pub resource: ResourceReceipt,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Evaluation {
    pub response: ResponsePacket,
    pub receipt: RunReceipt,
    pub scored: usize,
    pub correct: usize,
    pub abstained: usize,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum ContractError {
    Participant(ParticipantError),
    WrongResponseTaskId,
    WrongPredictionCount,
    TruthTaskIdMismatch,
    TruthLengthMismatch,
    InvalidPublicInput(AlgebraError),
}

impl From<ParticipantError> for ContractError {
    fn from(value: ParticipantError) -> Self {
        Self::Participant(value)
    }
}

pub fn evaluate<P: Participant>(
    participant: &mut P,
    task: &TaskPacket,
    truth: &EvaluatorTruth,
) -> Result<Evaluation, ContractError> {
    validate_task(task, truth)?;
    let identity = participant.identity();
    let start = Instant::now();
    let response = participant.run(task)?;
    let elapsed_call_nanos = start.elapsed().as_nanos();
    if response.task_id != task.task_id {
        return Err(ContractError::WrongResponseTaskId);
    }
    if response.predictions.len() != task.queries.len() {
        return Err(ContractError::WrongPredictionCount);
    }

    let mut scored = 0;
    let mut correct = 0;
    let mut abstained = 0;
    for (prediction, expected) in response.predictions.iter().zip(&truth.labels) {
        match prediction {
            Prediction::Output(value) => {
                scored += 1;
                correct += usize::from(value == expected);
            }
            Prediction::Unknown => abstained += 1,
        }
    }
    Ok(Evaluation {
        response,
        receipt: RunReceipt {
            task_id: task.task_id,
            participant: identity,
            query_count: task.queries.len(),
            resource: ResourceReceipt {
                elapsed_call_nanos,
                allocation_count: Err(NotMeasured::NoHostAllocatorInstrumentation),
                peak_memory_bytes: Err(NotMeasured::NoPeakMemoryInstrumentation),
            },
        },
        scored,
        correct,
        abstained,
    })
}

fn validate_task(task: &TaskPacket, truth: &EvaluatorTruth) -> Result<(), ContractError> {
    if truth.task_id != task.task_id {
        return Err(ContractError::TruthTaskIdMismatch);
    }
    if truth.labels.len() != task.queries.len() {
        return Err(ContractError::TruthLengthMismatch);
    }
    let history = PublicHistory::new(task.dimension, task.support.clone())
        .map_err(ContractError::InvalidPublicInput)?;
    for query in &task.queries {
        history
            .prediction_counts(*query)
            .map_err(ContractError::InvalidPublicInput)?;
    }
    Ok(())
}

/// Small reference fixture used only to test the adapter plumbing.
#[derive(Clone, Copy, Debug)]
pub struct ExactReferenceParticipant {
    pub identity: ParticipantIdentity,
}

impl Participant for ExactReferenceParticipant {
    fn identity(&self) -> ParticipantIdentity {
        self.identity
    }

    fn run(&mut self, task: &TaskPacket) -> Result<ResponsePacket, ParticipantError> {
        let history = PublicHistory::new(task.dimension, task.support.clone())
            .map_err(|_| ParticipantError::InputInvalid)?;
        let mut predictions = Vec::with_capacity(task.queries.len());
        for query in &task.queries {
            let counts = history
                .prediction_counts(*query)
                .map_err(|_| ParticipantError::InputInvalid)?;
            predictions.push(match counts.determined_output() {
                Some(value) => Prediction::Output(value),
                None => Prediction::Unknown,
            });
        }
        Ok(ResponsePacket {
            task_id: task.task_id,
            predictions,
        })
    }
}
