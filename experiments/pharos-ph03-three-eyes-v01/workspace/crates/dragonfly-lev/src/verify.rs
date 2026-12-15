//! Fault-injection hooks for verification (DL-00 section 14).
//!
//! Each [`Fault`] names one deliberate defect that the verification suite must detect.
//! Outside test builds every hook is a constant `false`, so production transitions carry
//! no branch for a fault and no fault can be enabled. Under `cfg(test)` a thread-local
//! selects at most one active fault, so parallel tests cannot interfere with each other.

/// One deliberate defect. The verification suite must detect each of the nine.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Fault {
    /// The accept verdict reports a distance one larger than the true value.
    AcceptDistance,
    /// Viability uses a strict bound, pruning states that can still accept.
    PrematurePrune,
    /// Clipping saturates at `k` instead of the sentinel `k + 1`.
    Saturation,
    /// The zero-column boundary is off by one: row `i` takes `i - 1` instead of `i`.
    BandBoundary,
    /// The deletion candidate is omitted from the recurrence.
    MissingDeletion,
    /// The insertion candidate is omitted from the recurrence.
    MissingInsertion,
    /// Substitution always costs one, so a matching scalar is charged.
    SubstitutionCost,
    /// The restricted adjacent transposition is omitted (OSA degrades to Levenshtein).
    MissingTransposition,
    /// A valid, incomplete multi-byte prefix is refused before its scalar completes.
    Utf8Incomplete,
}

#[cfg(test)]
std::thread_local! {
    static ACTIVE: core::cell::Cell<Option<Fault>> = const { core::cell::Cell::new(None) };
}

/// Whether `fault` is the active injected defect. Always `false` outside test builds.
#[cfg(test)]
#[inline]
pub(crate) fn injected(fault: Fault) -> bool {
    ACTIVE.with(|active| active.get() == Some(fault))
}

/// Whether `fault` is the active injected defect. Always `false` outside test builds.
#[cfg(not(test))]
#[inline(always)]
pub(crate) fn injected(_fault: Fault) -> bool {
    false
}

/// Enables one fault on the current thread until dropped.
#[cfg(test)]
pub(crate) struct FaultGuard;

#[cfg(test)]
impl FaultGuard {
    /// Activates `fault` for the lifetime of the guard.
    pub(crate) fn enable(fault: Fault) -> Self {
        ACTIVE.with(|active| active.set(Some(fault)));
        FaultGuard
    }
}

#[cfg(test)]
impl Drop for FaultGuard {
    fn drop(&mut self) {
        ACTIVE.with(|active| active.set(None));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn guard_activates_and_clears_one_fault() {
        assert!(!injected(Fault::Saturation));
        {
            let _guard = FaultGuard::enable(Fault::Saturation);
            assert!(injected(Fault::Saturation));
            assert!(!injected(Fault::BandBoundary));
        }
        assert!(!injected(Fault::Saturation));
    }
}

/// The nine injected defects against the shared batteries. Each must be caught.
#[cfg(test)]
mod fault_tests {
    use super::{Fault, FaultGuard};
    use crate::reference::{self, Kind};
    use crate::{ByteMatcher, Matcher, Policy, Radius};

    const ALL_FAULTS: [Fault; 9] = [
        Fault::AcceptDistance,
        Fault::PrematurePrune,
        Fault::Saturation,
        Fault::BandBoundary,
        Fault::MissingDeletion,
        Fault::MissingInsertion,
        Fault::SubstitutionCost,
        Fault::MissingTransposition,
        Fault::Utf8Incomplete,
    ];

    fn policy_of(kind: Kind) -> Policy {
        match kind {
            Kind::Levenshtein => Policy::Levenshtein,
            Kind::Osa => Policy::Osa,
        }
    }

    fn kernel_distance(kind: Kind, q: &str, t: &str, k: u8) -> Option<u8> {
        Matcher::new(q, policy_of(kind), Radius::new(k).unwrap())
            .unwrap()
            .distance(t)
    }

    fn kernel_viable(kind: Kind, q: &str, prefix: &str, k: u8) -> bool {
        let matcher = Matcher::new(q, policy_of(kind), Radius::new(k).unwrap()).unwrap();
        let mut state = matcher.start();
        for c in prefix.chars() {
            state = matcher.step(&state, c);
        }
        matcher.verdict(&state).viable
    }

    fn kernel_bytes(kind: Kind, q: &str, key: &[u8], k: u8) -> Option<u8> {
        ByteMatcher::new(q, policy_of(kind), Radius::new(k).unwrap())
            .unwrap()
            .distance(key)
    }

    /// The first failure across the three batteries, if any.
    fn first_failure() -> Option<String> {
        reference::check_distance(&kernel_distance)
            .err()
            .or_else(|| reference::check_viability(&kernel_viable).err())
            .or_else(|| reference::check_bytes(&kernel_bytes).err())
    }

    #[test]
    fn unfaulted_kernel_passes_every_battery() {
        assert_eq!(first_failure(), None);
    }

    #[test]
    fn every_injected_fault_is_detected_by_the_batteries() {
        for fault in ALL_FAULTS {
            let _guard = FaultGuard::enable(fault);
            assert!(first_failure().is_some(), "{fault:?} escaped every battery");
        }
    }
}
