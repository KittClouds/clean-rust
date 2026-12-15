//! Paired-design validator for BANK-08 causal intervention studies.
//! No mechanism state is read or mutated by this crate.

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum InterventionKind {
    FreezeVsLearn,
    Reset,
    Restore,
    Exchange,
    ReverseExposure,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum UpdateMode {
    Enabled,
    Frozen,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum Operation {
    SetUpdateMode(UpdateMode),
    Observe(u64),
    ResetState,
    RestoreState([u8; 32]),
    ExchangeState {
        donor_family: u128,
        donor_state_digest: Option<[u8; 32]>,
    },
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct ArmPlan {
    pub family_id: u128,
    pub initial_checkpoint: [u8; 32],
    pub public_surface_digest: [u8; 32],
    pub target_probe_digest: [u8; 32],
    pub protected_probe_digest: [u8; 32],
    pub operations: Vec<Operation>,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Capabilities {
    pub freeze_updates: bool,
    pub reset_state: bool,
    pub restore_checkpoint: bool,
    pub exchange_state: bool,
    pub reverse_exposure: bool,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Admission {
    Supported,
    Unsupported(InterventionKind),
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum PairError {
    FamilyMismatch,
    InitialCheckpointMismatch,
    PublicSurfaceMismatch,
    TargetProbeMismatch,
    ProtectedProbeMismatch,
    ExposureMismatch,
    UpdateModeMismatch,
    WrongUpdateModes,
    MissingOrDuplicateOperation,
    WrongResetPlacement,
    WrongRestoreCheckpoint,
    SelfExchange,
    MissingDonorDigest,
    NotExactReverse,
    UnexpectedOperation,
}

pub fn admission(kind: InterventionKind, capabilities: Capabilities) -> Admission {
    let supported = match kind {
        InterventionKind::FreezeVsLearn => capabilities.freeze_updates,
        InterventionKind::Reset => capabilities.reset_state,
        InterventionKind::Restore => capabilities.restore_checkpoint,
        InterventionKind::Exchange => capabilities.exchange_state,
        InterventionKind::ReverseExposure => capabilities.reverse_exposure,
    };
    if supported {
        Admission::Supported
    } else {
        Admission::Unsupported(kind)
    }
}

pub fn validate_pair(
    kind: InterventionKind,
    control: &ArmPlan,
    treatment: &ArmPlan,
) -> Result<(), PairError> {
    validate_shared_bindings(control, treatment)?;
    let control_exposures = exposure_sequence(control);
    let treatment_exposures = exposure_sequence(treatment);

    match kind {
        InterventionKind::FreezeVsLearn => {
            same_exposures(&control_exposures, &treatment_exposures)?;
            if update_modes(control) != [UpdateMode::Frozen]
                || update_modes(treatment) != [UpdateMode::Enabled]
                || !mode_precedes_exposure(control)
                || !mode_precedes_exposure(treatment)
            {
                return Err(PairError::WrongUpdateModes);
            }
            reject_non_update_operations(control)?;
            reject_non_update_operations(treatment)?;
        }
        InterventionKind::Reset => {
            same_exposures(&control_exposures, &treatment_exposures)?;
            same_update_modes(control, treatment)?;
            require_absent(control, |op| matches!(op, Operation::ResetState))?;
            require_exactly_one(treatment, |op| matches!(op, Operation::ResetState))?;
            reject_restore_or_exchange(control)?;
            reject_restore_or_exchange(treatment)?;
        }
        InterventionKind::Restore => {
            same_exposures(&control_exposures, &treatment_exposures)?;
            same_update_modes(control, treatment)?;
            require_absent(control, |op| matches!(op, Operation::RestoreState(_)))?;
            require_exactly_one(treatment, |op| matches!(op, Operation::RestoreState(_)))?;
            let restored = treatment.operations.iter().find_map(|op| match op {
                Operation::RestoreState(digest) => Some(digest),
                _ => None,
            });
            if restored != Some(&treatment.initial_checkpoint) {
                return Err(PairError::WrongRestoreCheckpoint);
            }
            reject_reset_or_exchange(control)?;
            reject_reset_or_exchange(treatment)?;
        }
        InterventionKind::Exchange => {
            same_exposures(&control_exposures, &treatment_exposures)?;
            same_update_modes(control, treatment)?;
            require_absent(control, |op| matches!(op, Operation::ExchangeState { .. }))?;
            require_exactly_one(treatment, |op| {
                matches!(op, Operation::ExchangeState { .. })
            })?;
            let (donor, digest) = treatment
                .operations
                .iter()
                .find_map(|op| match op {
                    Operation::ExchangeState {
                        donor_family,
                        donor_state_digest,
                    } => Some((donor_family, donor_state_digest)),
                    _ => None,
                })
                .ok_or(PairError::MissingOrDuplicateOperation)?;
            if donor == &treatment.family_id {
                return Err(PairError::SelfExchange);
            }
            if digest.is_none() {
                return Err(PairError::MissingDonorDigest);
            }
            reject_reset_or_restore(control)?;
            reject_reset_or_restore(treatment)?;
        }
        InterventionKind::ReverseExposure => {
            if treatment_exposures
                .iter()
                .rev()
                .copied()
                .collect::<Vec<_>>()
                != control_exposures
            {
                return Err(PairError::NotExactReverse);
            }
            reject_non_observation_operations(control)?;
            reject_non_observation_operations(treatment)?;
        }
    }
    Ok(())
}

fn validate_shared_bindings(control: &ArmPlan, treatment: &ArmPlan) -> Result<(), PairError> {
    if control.family_id != treatment.family_id {
        return Err(PairError::FamilyMismatch);
    }
    if control.initial_checkpoint != treatment.initial_checkpoint {
        return Err(PairError::InitialCheckpointMismatch);
    }
    if control.public_surface_digest != treatment.public_surface_digest {
        return Err(PairError::PublicSurfaceMismatch);
    }
    if control.target_probe_digest != treatment.target_probe_digest {
        return Err(PairError::TargetProbeMismatch);
    }
    if control.protected_probe_digest != treatment.protected_probe_digest {
        return Err(PairError::ProtectedProbeMismatch);
    }
    Ok(())
}

fn exposure_sequence(plan: &ArmPlan) -> Vec<u64> {
    plan.operations
        .iter()
        .filter_map(|op| match op {
            Operation::Observe(id) => Some(*id),
            _ => None,
        })
        .collect()
}

fn update_modes(plan: &ArmPlan) -> Vec<UpdateMode> {
    plan.operations
        .iter()
        .filter_map(|op| match op {
            Operation::SetUpdateMode(mode) => Some(*mode),
            _ => None,
        })
        .collect()
}

fn mode_precedes_exposure(plan: &ArmPlan) -> bool {
    let Some(mode_index) = plan
        .operations
        .iter()
        .position(|op| matches!(op, Operation::SetUpdateMode(_)))
    else {
        return false;
    };
    let Some(exposure_index) = plan
        .operations
        .iter()
        .position(|op| matches!(op, Operation::Observe(_)))
    else {
        return false;
    };
    mode_index < exposure_index
}

fn same_exposures(left: &[u64], right: &[u64]) -> Result<(), PairError> {
    if left == right {
        Ok(())
    } else {
        Err(PairError::ExposureMismatch)
    }
}

fn same_update_modes(control: &ArmPlan, treatment: &ArmPlan) -> Result<(), PairError> {
    if update_modes(control) == update_modes(treatment) {
        Ok(())
    } else {
        Err(PairError::UpdateModeMismatch)
    }
}

fn require_exactly_one(plan: &ArmPlan, pred: impl Fn(&Operation) -> bool) -> Result<(), PairError> {
    if plan.operations.iter().filter(|op| pred(op)).count() == 1 {
        Ok(())
    } else {
        Err(PairError::MissingOrDuplicateOperation)
    }
}

fn require_absent(plan: &ArmPlan, pred: impl Fn(&Operation) -> bool) -> Result<(), PairError> {
    if plan.operations.iter().any(pred) {
        Err(PairError::UnexpectedOperation)
    } else {
        Ok(())
    }
}

fn reject_non_update_operations(plan: &ArmPlan) -> Result<(), PairError> {
    if plan.operations.iter().any(|op| {
        matches!(
            op,
            Operation::ResetState | Operation::RestoreState(_) | Operation::ExchangeState { .. }
        )
    }) {
        Err(PairError::UnexpectedOperation)
    } else {
        Ok(())
    }
}

fn reject_restore_or_exchange(plan: &ArmPlan) -> Result<(), PairError> {
    if plan.operations.iter().any(|op| {
        matches!(
            op,
            Operation::RestoreState(_) | Operation::ExchangeState { .. }
        )
    }) {
        Err(PairError::UnexpectedOperation)
    } else {
        Ok(())
    }
}

fn reject_reset_or_exchange(plan: &ArmPlan) -> Result<(), PairError> {
    if plan
        .operations
        .iter()
        .any(|op| matches!(op, Operation::ResetState | Operation::ExchangeState { .. }))
    {
        Err(PairError::UnexpectedOperation)
    } else {
        Ok(())
    }
}

fn reject_reset_or_restore(plan: &ArmPlan) -> Result<(), PairError> {
    if plan
        .operations
        .iter()
        .any(|op| matches!(op, Operation::ResetState | Operation::RestoreState(_)))
    {
        Err(PairError::UnexpectedOperation)
    } else {
        Ok(())
    }
}

fn reject_non_observation_operations(plan: &ArmPlan) -> Result<(), PairError> {
    if plan
        .operations
        .iter()
        .any(|op| !matches!(op, Operation::Observe(_)))
    {
        Err(PairError::UnexpectedOperation)
    } else {
        Ok(())
    }
}
