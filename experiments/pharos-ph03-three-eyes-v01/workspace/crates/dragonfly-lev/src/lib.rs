//! Dragonfly III: a bounded Levenshtein and OSA edit automaton over Unicode scalar values.
//!
//! - [`Matcher`] is a prepared query with a [`Policy`] and a [`Radius`] of `0..=2`.
//! - [`EditState`] is an opaque `Copy` state. Transitions do not allocate.
//! - [`Verdict`] reports `accept` (a distance when the consumed text is admitted) and
//!   `viable` (a conservative test that some continuation can still be admitted).
//! - [`ByteMatcher`] consumes UTF-8 bytes incrementally, for byte-keyed dictionaries.
//! - [`alex_profile`] is the legacy compatibility profile, kept separate from the kernel.
//!
//! The crate is dependency-free and contains no `unsafe` code.

#![forbid(unsafe_code)]

pub mod alex_profile;
mod bytes;
mod matcher;
mod policy;
mod verify;

/// The independent oracle, compiled only for tests (see `tests/support/reference.rs`).
#[cfg(test)]
#[path = "../tests/support/reference.rs"]
mod reference;

pub use bytes::{ByteMatcher, ByteState};
pub use matcher::{EditState, Matcher, Verdict};
pub use policy::{LevError, Policy, Radius, MAX_QUERY_SCALARS, MAX_RADIUS};

#[cfg(test)]
mod smoke {
    use super::*;

    fn distance(query: &str, policy: Policy, k: u8, text: &str) -> Option<u8> {
        Matcher::new(query, policy, Radius::new(k).unwrap())
            .unwrap()
            .distance(text)
    }

    #[test]
    fn levenshtein_and_osa_diverge_on_adjacent_transposition() {
        assert_eq!(distance("ca", Policy::Osa, 1, "ac"), Some(1));
        assert_eq!(distance("ca", Policy::Levenshtein, 1, "ac"), None);
        assert_eq!(distance("ca", Policy::Levenshtein, 2, "ac"), Some(2));
    }

    #[test]
    fn restricted_osa_is_not_unrestricted_damerau() {
        // Unrestricted Damerau-Levenshtein gives 2 here; restricted OSA gives 3.
        assert_eq!(distance("ca", Policy::Osa, 2, "abc"), None);
    }

    #[test]
    fn empty_query_accepts_only_within_radius() {
        assert_eq!(distance("", Policy::Osa, 0, ""), Some(0));
        assert_eq!(distance("", Policy::Osa, 2, "ab"), Some(2));
        assert_eq!(distance("", Policy::Osa, 1, "ab"), None);
    }

    #[test]
    fn scalars_not_bytes_are_counted() {
        assert_eq!(distance("e", Policy::Levenshtein, 1, "\u{e9}"), Some(1));
        assert_eq!(
            distance("\u{e9}", Policy::Levenshtein, 0, "\u{e9}"),
            Some(0)
        );
    }

    #[test]
    fn byte_adapter_matches_scalars_and_refuses_partial_keys() {
        let m = ByteMatcher::new("\u{e9}", Policy::Osa, Radius::ZERO).unwrap();
        assert_eq!(m.distance("\u{e9}".as_bytes()), Some(0));
        assert_eq!(m.distance(&[0xC3]), None);
        assert_eq!(m.distance(&[0xC3, 0x28]), None);
    }

    #[test]
    fn overlong_query_is_refused_with_a_typed_error() {
        let query = "a".repeat(MAX_QUERY_SCALARS + 1);
        assert_eq!(
            Matcher::new(&query, Policy::Osa, Radius::ONE).unwrap_err(),
            LevError::QueryTooLong {
                scalars: MAX_QUERY_SCALARS + 1,
                limit: MAX_QUERY_SCALARS
            }
        );
    }
}
