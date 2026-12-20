//! Integration verification for `dragonfly-lev` (DL-00 sections 2, 5, 7, 8 and 11).
//!
//! The kernel is compared against an independent full-matrix oracle over exhaustive and
//! seeded domains, against hand-checked fixtures, and against the recovered Alex rules.

#[path = "support/reference.rs"]
mod reference;

use dragonfly_lev::alex_profile::{self, Admission};
use dragonfly_lev::{ByteMatcher, LevError, Matcher, Policy, Radius, MAX_QUERY_SCALARS};
use reference::Kind;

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

/// `(query, text, Levenshtein distance, OSA distance)`, hand-checked.
const FIXTURES: &[(&str, &str, usize, usize)] = &[
    ("kitten", "sitting", 3, 3),
    ("flaw", "lawn", 2, 2),
    // Unrestricted Damerau-Levenshtein gives 2 here. Restricted OSA gives 3.
    ("ca", "abc", 3, 3),
    ("ca", "ac", 2, 1),
    ("ab", "ba", 2, 1),
    ("abcd", "acbd", 2, 1),
    ("abc", "xyz", 3, 3),
    ("", "", 0, 0),
    ("", "ab", 2, 2),
    ("a", "", 1, 1),
    ("\u{e9}", "e", 1, 1),
    ("\u{20ac}", "E", 1, 1),
    ("\u{1f600}", "\u{1f601}", 1, 1),
    ("a\u{20ac}b", "a\u{20ac}b", 0, 0),
    ("h\u{e9}llo", "hello", 1, 1),
    ("ab\u{e9}", "a\u{e9}b", 2, 1),
    // The discriminating table of DL-00 section 2.
    ("dragonfly", "dragonfly", 0, 0),
    ("dragonfly", "dragonfy", 1, 1),
    ("dragonfly", "drgaonfly", 2, 1),
    // Composed and decomposed forms are distinct scalar sequences.
    ("\u{e9}", "e\u{301}", 2, 2),
];

#[test]
fn hand_fixtures_match_the_oracle_and_the_kernel_at_every_radius() {
    for &(q, t, lev, osa) in FIXTURES {
        let qc: Vec<char> = q.chars().collect();
        let tc: Vec<char> = t.chars().collect();
        assert_eq!(
            reference::full_distance(Kind::Levenshtein, &qc, &tc),
            lev,
            "oracle Lev {q:?} {t:?}"
        );
        assert_eq!(
            reference::full_distance(Kind::Osa, &qc, &tc),
            osa,
            "oracle OSA {q:?} {t:?}"
        );
        for k in 0..=2u8 {
            for (kind, full) in [(Kind::Levenshtein, lev), (Kind::Osa, osa)] {
                let expected = if full <= usize::from(k) {
                    Some(full as u8)
                } else {
                    None
                };
                assert_eq!(
                    kernel_distance(kind, q, t, k),
                    expected,
                    "{kind:?} k={k} {q:?} {t:?}"
                );
                let bytes = ByteMatcher::new(q, policy_of(kind), Radius::new(k).unwrap())
                    .unwrap()
                    .distance(t.as_bytes());
                assert_eq!(bytes, expected, "bytes {kind:?} k={k} {q:?} {t:?}");
            }
        }
    }
}

#[test]
fn restricted_osa_is_not_unrestricted_damerau_levenshtein() {
    assert_eq!(kernel_distance(Kind::Osa, "ca", "abc", 2), None);
    assert_eq!(kernel_distance(Kind::Levenshtein, "ca", "ac", 1), None);
    assert_eq!(kernel_distance(Kind::Osa, "ca", "ac", 1), Some(1));
}

#[test]
fn kernel_matches_the_oracle_on_exhaustive_and_seeded_domains() {
    reference::check_distance(&kernel_distance).unwrap();
}

#[test]
fn pruning_never_drops_a_prefix_that_can_still_be_admitted() {
    reference::check_viability(&kernel_viable).unwrap();
}

#[test]
fn utf8_adapter_admits_exactly_the_well_formed_admitted_scalars() {
    reference::check_bytes(&kernel_bytes).unwrap();
}

#[test]
fn refusals_are_typed_and_explicit() {
    assert_eq!(Radius::new(3), Err(LevError::UnsupportedRadius(3)));
    let too_long = "a".repeat(MAX_QUERY_SCALARS + 1);
    assert_eq!(
        Matcher::new(&too_long, Policy::Osa, Radius::ONE).unwrap_err(),
        LevError::QueryTooLong {
            scalars: MAX_QUERY_SCALARS + 1,
            limit: MAX_QUERY_SCALARS
        }
    );
    assert!(Matcher::new(&"a".repeat(MAX_QUERY_SCALARS), Policy::Osa, Radius::TWO).is_ok());
    // The envelope counts scalar values, not bytes: 32 three-byte scalars are admitted.
    let wide = "\u{20ac}".repeat(MAX_QUERY_SCALARS);
    assert!(Matcher::new(&wide, Policy::Levenshtein, Radius::ONE).is_ok());
}

#[test]
fn alex_profile_agrees_with_the_recovered_rules_on_a_dense_pool() {
    let pool = reference::strings_over(&['a', 'b', '\u{e9}'], 3);
    for q in &pool {
        for c in &pool {
            let qc: Vec<char> = q.chars().collect();
            let cc: Vec<char> = c.chars().collect();
            let expected = if q == c {
                Admission::Exact
            } else if q.len() < 4 || c.len() < 4 || q.chars().next() != c.chars().next() {
                Admission::Rejected
            } else {
                let radius = if q.len() <= 5 && c.len() <= 5 { 1 } else { 2 };
                let distance = reference::full_distance(Kind::Osa, &qc, &cc);
                if distance <= radius {
                    Admission::Approximate {
                        distance: distance as u8,
                        radius: radius as u8,
                    }
                } else {
                    Admission::Rejected
                }
            };
            assert_eq!(
                alex_profile::admit(q, c).unwrap(),
                expected,
                "{q:?} vs {c:?}"
            );
        }
    }
}
