//! Legacy Alex compatibility profile (DL-00 section 8).
//!
//! This is a separate module, not a property of the general kernel. It reproduces the
//! admission rules of the legacy `dl_within` / `tok_match` path for the sections the
//! contract names, and nothing more: anchor construction, scope eligibility and selection
//! priority belong to the consumer. The profile does not claim complete Alex parity.

use crate::matcher::Matcher;
use crate::policy::{LevError, Policy, Radius};

/// Legacy minimum on each side, counted in UTF-8 bytes (`tok_match`).
const MIN_BYTES: usize = 4;

/// Legacy limit on non-exact inputs, counted in Unicode scalar values on each side.
const MAX_NON_EXACT_SCALARS: usize = 32;

/// The result of the legacy admission check for one pair.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Admission {
    /// Byte-identical strings. Accepted first, with no length restriction and no DP run.
    Exact,
    /// Admitted within the legacy radius. `distance` is the OSA distance.
    Approximate {
        /// The OSA distance between query and candidate.
        distance: u8,
        /// The radius the legacy rule permitted for this pair.
        radius: u8,
    },
    /// Refused by the legacy admission rules, or the distance exceeds the permitted radius.
    Rejected,
}

/// The radius the legacy rule permits for a pair: `1` when both byte lengths are at most
/// five, otherwise `2`.
pub fn radius_for(query: &str, candidate: &str) -> Radius {
    if query.len() <= 5 && candidate.len() <= 5 {
        Radius::ONE
    } else {
        Radius::TWO
    }
}

/// Applies the legacy admission rules to `query` against `candidate`.
///
/// A non-exact input longer than 32 scalar values on either side returns an explicit
/// [`LevError::Unsupported`]. It is never silently rejected.
pub fn admit(query: &str, candidate: &str) -> Result<Admission, LevError> {
    if query == candidate {
        return Ok(Admission::Exact);
    }
    if query.len() < MIN_BYTES || candidate.len() < MIN_BYTES {
        return Ok(Admission::Rejected);
    }
    if query.chars().next() != candidate.chars().next() {
        return Ok(Admission::Rejected);
    }
    if query.chars().count() > MAX_NON_EXACT_SCALARS
        || candidate.chars().count() > MAX_NON_EXACT_SCALARS
    {
        return Err(LevError::Unsupported(
            "non-exact input exceeds 32 scalar values on one side",
        ));
    }
    let radius = radius_for(query, candidate);
    let matcher = Matcher::new(query, Policy::Osa, radius)?;
    Ok(match matcher.distance(candidate) {
        Some(distance) => Admission::Approximate {
            distance,
            radius: radius.get(),
        },
        None => Admission::Rejected,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn exact_equality_precedes_every_other_rule() {
        assert_eq!(admit("ab", "ab"), Ok(Admission::Exact));
        let long = "x".repeat(40);
        assert_eq!(admit(&long, &long), Ok(Admission::Exact));
    }

    #[test]
    fn short_inputs_are_refused_by_byte_count() {
        assert_eq!(admit("abc", "abcx"), Ok(Admission::Rejected));
    }

    #[test]
    fn first_scalar_must_agree() {
        assert_eq!(admit("abcd", "xbcd"), Ok(Admission::Rejected));
    }

    #[test]
    fn radius_one_for_short_byte_lengths_and_transposition_admitted() {
        assert_eq!(
            admit("abcd", "abdc"),
            Ok(Admission::Approximate {
                distance: 1,
                radius: 1
            })
        );
    }

    #[test]
    fn radius_two_once_either_side_exceeds_five_bytes() {
        assert_eq!(radius_for("abcde", "abcd"), Radius::ONE);
        assert_eq!(radius_for("abcdef", "abcd"), Radius::TWO);
        assert_eq!(
            admit("abcdefg", "abcdefgh"),
            Ok(Admission::Approximate {
                distance: 1,
                radius: 2
            })
        );
    }

    #[test]
    fn oversized_non_exact_input_is_explicitly_unsupported() {
        let long = format!("a{}", "b".repeat(32));
        let other = format!("a{}", "c".repeat(32));
        assert!(matches!(
            admit(&long, &other),
            Err(LevError::Unsupported(_))
        ));
    }
}
