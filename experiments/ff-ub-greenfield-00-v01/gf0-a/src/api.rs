//! Canonical observer-action types. STOP is distinct from every candidate ID.

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub struct CandidateId(pub u32);

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum ObserverAction {
    Select(CandidateId),
    Stop,
    Unavailable,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum TerminalEvidence {
    Unobserved,
    GoalReached,
    NoApplicableContinuation,
    Unavailable,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum LegacyAction {
    Continue(CandidateId),
    Stop,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum BlockedReason {
    ObserverUnavailable,
    TerminalEvidenceUnavailable,
    NoApplicableContinuation,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum UnknownReason {
    ObserverDisagreement,
    StopWithoutTerminalEvidence,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum TypedAction {
    Continue(CandidateId),
    Complete,
    Blocked(BlockedReason),
    Unknown(UnknownReason),
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum InputError {
    DuplicateCandidateId(CandidateId),
    SelectedCandidateOutsideMenu(CandidateId),
}

/// A validated, allocation-free view of unique candidate identities.
#[derive(Clone, Copy, Debug)]
pub struct CandidateMenu<'a> {
    ids: &'a [CandidateId],
}

impl<'a> CandidateMenu<'a> {
    /// Validates uniqueness once; the borrowed slice remains owned by the caller.
    pub fn new(ids: &'a [CandidateId]) -> Result<Self, InputError> {
        for (index, id) in ids.iter().enumerate() {
            if ids[index + 1..].contains(id) {
                return Err(InputError::DuplicateCandidateId(*id));
            }
        }
        Ok(Self { ids })
    }

    #[must_use]
    pub fn contains(&self, id: CandidateId) -> bool {
        self.ids.contains(&id)
    }

    #[must_use]
    pub fn ids(&self) -> &[CandidateId] {
        self.ids
    }
}
