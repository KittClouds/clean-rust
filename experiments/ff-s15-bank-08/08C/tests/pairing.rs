use bank08_causal_pairing::{
    admission, validate_pair, Admission, ArmPlan, Capabilities, InterventionKind, Operation,
    PairError, UpdateMode,
};

fn base(operations: Vec<Operation>) -> ArmPlan {
    ArmPlan {
        family_id: 9,
        initial_checkpoint: [1; 32],
        public_surface_digest: [2; 32],
        target_probe_digest: [3; 32],
        protected_probe_digest: [4; 32],
        operations,
    }
}

#[test]
fn freeze_vs_learn_requires_same_exposure_and_shared_probes() {
    let control = base(vec![
        Operation::SetUpdateMode(UpdateMode::Frozen),
        Operation::Observe(10),
        Operation::Observe(11),
    ]);
    let treatment = base(vec![
        Operation::SetUpdateMode(UpdateMode::Enabled),
        Operation::Observe(10),
        Operation::Observe(11),
    ]);
    assert_eq!(
        validate_pair(InterventionKind::FreezeVsLearn, &control, &treatment),
        Ok(())
    );

    let mut wrong = treatment.clone();
    wrong.protected_probe_digest = [5; 32];
    assert_eq!(
        validate_pair(InterventionKind::FreezeVsLearn, &control, &wrong),
        Err(PairError::ProtectedProbeMismatch)
    );

    let late_mode = base(vec![
        Operation::Observe(10),
        Operation::SetUpdateMode(UpdateMode::Enabled),
        Operation::Observe(11),
    ]);
    assert_eq!(
        validate_pair(InterventionKind::FreezeVsLearn, &control, &late_mode),
        Err(PairError::WrongUpdateModes)
    );
}

#[test]
fn reset_and_restore_are_explicit_distinct_interventions() {
    let control = base(vec![Operation::Observe(10), Operation::Observe(11)]);
    let reset = base(vec![
        Operation::Observe(10),
        Operation::ResetState,
        Operation::Observe(11),
    ]);
    assert_eq!(
        validate_pair(InterventionKind::Reset, &control, &reset),
        Ok(())
    );

    let changed_mode = base(vec![
        Operation::SetUpdateMode(UpdateMode::Enabled),
        Operation::Observe(10),
        Operation::ResetState,
        Operation::Observe(11),
    ]);
    assert_eq!(
        validate_pair(InterventionKind::Reset, &control, &changed_mode),
        Err(PairError::UpdateModeMismatch)
    );

    let mixed_intervention = base(vec![
        Operation::Observe(10),
        Operation::ResetState,
        Operation::RestoreState([1; 32]),
        Operation::Observe(11),
    ]);
    assert_eq!(
        validate_pair(InterventionKind::Reset, &control, &mixed_intervention),
        Err(PairError::UnexpectedOperation)
    );

    let restored = base(vec![
        Operation::Observe(10),
        Operation::RestoreState([1; 32]),
        Operation::Observe(11),
    ]);
    assert_eq!(
        validate_pair(InterventionKind::Restore, &control, &restored),
        Ok(())
    );
    let wrong_restore = base(vec![
        Operation::RestoreState([8; 32]),
        Operation::Observe(10),
        Operation::Observe(11),
    ]);
    assert_eq!(
        validate_pair(InterventionKind::Restore, &control, &wrong_restore),
        Err(PairError::WrongRestoreCheckpoint)
    );
}

#[test]
fn exchange_requires_distinct_donor_and_state_identity() {
    let control = base(vec![Operation::Observe(10)]);
    let valid = base(vec![
        Operation::ExchangeState {
            donor_family: 12,
            donor_state_digest: Some([7; 32]),
        },
        Operation::Observe(10),
    ]);
    assert_eq!(
        validate_pair(InterventionKind::Exchange, &control, &valid),
        Ok(())
    );

    let self_exchange = base(vec![
        Operation::ExchangeState {
            donor_family: 9,
            donor_state_digest: Some([7; 32]),
        },
        Operation::Observe(10),
    ]);
    assert_eq!(
        validate_pair(InterventionKind::Exchange, &control, &self_exchange),
        Err(PairError::SelfExchange)
    );

    let missing_digest = base(vec![
        Operation::ExchangeState {
            donor_family: 12,
            donor_state_digest: None,
        },
        Operation::Observe(10),
    ]);
    assert_eq!(
        validate_pair(InterventionKind::Exchange, &control, &missing_digest),
        Err(PairError::MissingDonorDigest)
    );
}

#[test]
fn reversal_requires_exact_reverse_with_no_membership_change() {
    let control = base(vec![
        Operation::Observe(1),
        Operation::Observe(2),
        Operation::Observe(3),
    ]);
    let reverse = base(vec![
        Operation::Observe(3),
        Operation::Observe(2),
        Operation::Observe(1),
    ]);
    assert_eq!(
        validate_pair(InterventionKind::ReverseExposure, &control, &reverse),
        Ok(())
    );
    let wrong = base(vec![
        Operation::Observe(3),
        Operation::Observe(1),
        Operation::Observe(2),
    ]);
    assert_eq!(
        validate_pair(InterventionKind::ReverseExposure, &control, &wrong),
        Err(PairError::NotExactReverse)
    );
}

#[test]
fn unsupported_intervention_is_not_a_measured_failure() {
    let caps = Capabilities {
        freeze_updates: true,
        reset_state: false,
        restore_checkpoint: true,
        exchange_state: false,
        reverse_exposure: true,
    };
    assert_eq!(
        admission(InterventionKind::Reset, caps),
        Admission::Unsupported(InterventionKind::Reset)
    );
    assert_eq!(
        admission(InterventionKind::FreezeVsLearn, caps),
        Admission::Supported
    );
}
