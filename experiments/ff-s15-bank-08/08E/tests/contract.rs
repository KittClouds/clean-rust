use bank08_adapter_contract::{
    evaluate, ContractError, EvaluatorTruth, ExactReferenceParticipant, Participant,
    ParticipantError, ParticipantIdentity, ParticipantIdentity as Identity, Prediction,
    ResponsePacket, TaskPacket,
};
use bank08_exact_algebra::Example;

fn task() -> (TaskPacket, EvaluatorTruth) {
    (
        TaskPacket {
            task_id: 77,
            dimension: 2,
            support: vec![
                Example {
                    input: 0b01,
                    output: true,
                },
                Example {
                    input: 0b10,
                    output: false,
                },
            ],
            queries: vec![0b11, 0b00],
        },
        EvaluatorTruth {
            task_id: 77,
            labels: vec![true, false],
        },
    )
}

#[test]
fn reference_fixture_preserves_identification_and_unknown() {
    let (task, truth) = task();
    let mut participant = ExactReferenceParticipant {
        identity: ParticipantIdentity {
            participant_id: 3,
            build_id: 4,
        },
    };
    let result = evaluate(&mut participant, &task, &truth).expect("contract result");
    assert_eq!(
        result.response.predictions,
        vec![Prediction::Output(true), Prediction::Output(false)]
    );
    assert_eq!(result.correct, 2);
    assert_eq!(result.scored, 2);
    assert_eq!(result.receipt.task_id, task.task_id);
    assert!(result.receipt.resource.allocation_count.is_err());
    assert!(result.receipt.resource.peak_memory_bytes.is_err());
}

struct AlwaysUnknown(Identity);

impl Participant for AlwaysUnknown {
    fn identity(&self) -> Identity {
        self.0
    }

    fn run(&mut self, task: &TaskPacket) -> Result<ResponsePacket, ParticipantError> {
        Ok(ResponsePacket {
            task_id: task.task_id,
            predictions: vec![Prediction::Unknown; task.queries.len()],
        })
    }
}

#[test]
fn unknown_is_a_valid_unscored_response() {
    let (task, truth) = task();
    let mut participant = AlwaysUnknown(Identity {
        participant_id: 5,
        build_id: 6,
    });
    let result = evaluate(&mut participant, &task, &truth).expect("valid abstentions");
    assert_eq!(result.correct, 0);
    assert_eq!(result.scored, 0);
    assert_eq!(result.abstained, 2);
}

struct WrongBinding(Identity);

impl Participant for WrongBinding {
    fn identity(&self) -> Identity {
        self.0
    }

    fn run(&mut self, _task: &TaskPacket) -> Result<ResponsePacket, ParticipantError> {
        Ok(ResponsePacket {
            task_id: 999,
            predictions: vec![Prediction::Unknown; 2],
        })
    }
}

#[test]
fn response_must_bind_to_task_and_query_count() {
    let (task, truth) = task();
    let identity = Identity {
        participant_id: 7,
        build_id: 8,
    };
    let mut wrong_id = WrongBinding(identity);
    assert!(matches!(
        evaluate(&mut wrong_id, &task, &truth),
        Err(ContractError::WrongResponseTaskId)
    ));

    struct ShortResponse(Identity);
    impl Participant for ShortResponse {
        fn identity(&self) -> Identity {
            self.0
        }
        fn run(&mut self, task: &TaskPacket) -> Result<ResponsePacket, ParticipantError> {
            Ok(ResponsePacket {
                task_id: task.task_id,
                predictions: vec![Prediction::Unknown],
            })
        }
    }
    let mut short = ShortResponse(identity);
    assert!(matches!(
        evaluate(&mut short, &task, &truth),
        Err(ContractError::WrongPredictionCount)
    ));
}

#[test]
fn evaluator_truth_is_bound_and_length_checked_before_invocation() {
    let (task, mut truth) = task();
    truth.task_id += 1;
    let mut participant = ExactReferenceParticipant {
        identity: ParticipantIdentity {
            participant_id: 9,
            build_id: 10,
        },
    };
    assert!(matches!(
        evaluate(&mut participant, &task, &truth),
        Err(ContractError::TruthTaskIdMismatch)
    ));
    truth.task_id = task.task_id;
    truth.labels.pop();
    assert!(matches!(
        evaluate(&mut participant, &task, &truth),
        Err(ContractError::TruthLengthMismatch)
    ));
}
