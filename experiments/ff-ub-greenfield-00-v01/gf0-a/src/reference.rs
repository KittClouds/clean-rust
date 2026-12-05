//! Independent deterministic specification implementation.
//!
//! This module does not call production composition or validation helpers.

use crate::api::{
    BlockedReason, CandidateId, CandidateMenu, InputError, LegacyAction, ObserverAction,
    TerminalEvidence, TypedAction, UnknownReason,
};

#[derive(Clone, Copy)]
enum Signal {
    Candidate(CandidateId),
    Decline,
    Missing,
}

fn reference_decode(action: ObserverAction, menu: CandidateMenu<'_>) -> Result<Signal, InputError> {
    match action {
        ObserverAction::Select(id) => {
            let present = menu.ids().iter().any(|candidate| candidate.0 == id.0);
            if present {
                Ok(Signal::Candidate(id))
            } else {
                Err(InputError::SelectedCandidateOutsideMenu(id))
            }
        }
        ObserverAction::Stop => Ok(Signal::Decline),
        ObserverAction::Unavailable => Ok(Signal::Missing),
    }
}

pub fn reference_legacy(
    q: ObserverAction,
    n: ObserverAction,
    menu: CandidateMenu<'_>,
) -> Result<LegacyAction, InputError> {
    let left = reference_decode(q, menu)?;
    let right = reference_decode(n, menu)?;
    match (left, right) {
        (Signal::Candidate(a), Signal::Candidate(b)) if a.0 == b.0 => Ok(LegacyAction::Continue(a)),
        _ => Ok(LegacyAction::Stop),
    }
}

pub fn reference_typed(
    q: ObserverAction,
    n: ObserverAction,
    terminal: TerminalEvidence,
    menu: CandidateMenu<'_>,
) -> Result<TypedAction, InputError> {
    let left = reference_decode(q, menu)?;
    let right = reference_decode(n, menu)?;

    if terminal == TerminalEvidence::GoalReached {
        return Ok(TypedAction::Complete);
    }
    if terminal == TerminalEvidence::NoApplicableContinuation {
        return Ok(TypedAction::Blocked(
            BlockedReason::NoApplicableContinuation,
        ));
    }
    if terminal == TerminalEvidence::Unavailable {
        return Ok(TypedAction::Blocked(
            BlockedReason::TerminalEvidenceUnavailable,
        ));
    }

    if matches!(left, Signal::Missing) || matches!(right, Signal::Missing) {
        return Ok(TypedAction::Blocked(BlockedReason::ObserverUnavailable));
    }

    match (left, right) {
        (Signal::Candidate(a), Signal::Candidate(b)) if a.0 == b.0 => Ok(TypedAction::Continue(a)),
        (Signal::Decline, Signal::Decline) => Ok(TypedAction::Unknown(
            UnknownReason::StopWithoutTerminalEvidence,
        )),
        _ => Ok(TypedAction::Unknown(UnknownReason::ObserverDisagreement)),
    }
}
