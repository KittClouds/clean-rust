//! Production GF-C0 composition implementations.

use crate::api::{
    BlockedReason, CandidateMenu, InputError, LegacyAction, ObserverAction, TerminalEvidence,
    TypedAction, UnknownReason,
};

fn validate_action(action: ObserverAction, menu: CandidateMenu<'_>) -> Result<(), InputError> {
    if let ObserverAction::Select(id) = action {
        if !menu.contains(id) {
            return Err(InputError::SelectedCandidateOutsideMenu(id));
        }
    }
    Ok(())
}

fn legacy_from_validated(q: ObserverAction, n: ObserverAction) -> LegacyAction {
    match (q, n) {
        (ObserverAction::Select(q_id), ObserverAction::Select(n_id)) if q_id == n_id => {
            LegacyAction::Continue(q_id)
        }
        _ => LegacyAction::Stop,
    }
}

/// Conjunctive legacy adapter: only exact same-candidate SELECT/SELECT continues.
pub fn gf_c0_legacy(
    q: ObserverAction,
    n: ObserverAction,
    menu: CandidateMenu<'_>,
) -> Result<LegacyAction, InputError> {
    validate_action(q, menu)?;
    validate_action(n, menu)?;
    Ok(legacy_from_validated(q, n))
}

/// Q-first form. It skips N only when Q already forces the binary STOP result.
pub fn gf_c0_legacy_q_first<F>(
    q: ObserverAction,
    observe_n: F,
    menu: CandidateMenu<'_>,
) -> Result<LegacyAction, InputError>
where
    F: FnOnce() -> ObserverAction,
{
    validate_action(q, menu)?;
    match q {
        ObserverAction::Stop | ObserverAction::Unavailable => Ok(LegacyAction::Stop),
        ObserverAction::Select(_) => {
            let n = observe_n();
            validate_action(n, menu)?;
            Ok(legacy_from_validated(q, n))
        }
    }
}

/// Uncertainty-preserving composition. COMPLETE requires explicit GoalReached
/// evidence; two observer STOPs alone remain UNKNOWN.
pub fn gf_c0_typed(
    q: ObserverAction,
    n: ObserverAction,
    terminal: TerminalEvidence,
    menu: CandidateMenu<'_>,
) -> Result<TypedAction, InputError> {
    validate_action(q, menu)?;
    validate_action(n, menu)?;

    match terminal {
        TerminalEvidence::GoalReached => return Ok(TypedAction::Complete),
        TerminalEvidence::NoApplicableContinuation => {
            return Ok(TypedAction::Blocked(
                BlockedReason::NoApplicableContinuation,
            ));
        }
        TerminalEvidence::Unavailable => {
            return Ok(TypedAction::Blocked(
                BlockedReason::TerminalEvidenceUnavailable,
            ));
        }
        TerminalEvidence::Unobserved => {}
    }

    match (q, n) {
        (ObserverAction::Unavailable, _) | (_, ObserverAction::Unavailable) => {
            Ok(TypedAction::Blocked(BlockedReason::ObserverUnavailable))
        }
        (ObserverAction::Select(q_id), ObserverAction::Select(n_id)) if q_id == n_id => {
            Ok(TypedAction::Continue(q_id))
        }
        (ObserverAction::Stop, ObserverAction::Stop) => Ok(TypedAction::Unknown(
            UnknownReason::StopWithoutTerminalEvidence,
        )),
        _ => Ok(TypedAction::Unknown(UnknownReason::ObserverDisagreement)),
    }
}
