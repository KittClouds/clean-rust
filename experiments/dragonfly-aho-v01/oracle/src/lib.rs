//! DA-01 independent oracle for Dragonfly I.
//!
//! This crate shares no code with the Dragonfly kernel. Every function here is written
//! directly from the behavioural contract
//! (`experiments/dragonfly-aho-v01/contracts/DRAGONFLY-ALEX-BEHAVIORAL-CONTRACT-V01.md`).
//! The reference matchers enumerate occurrences by direct byte comparison. They build no
//! trie, no failure links, no transition table and no output chain.

use std::cmp::Reverse;
use std::collections::HashMap;

pub mod fixtures;

/// Joiner characters that survive canonicalization (contract section 3). U+00B7 is included,
/// so canonical text is not ASCII-only.
pub const JOINERS: [char; 8] = ['\'', '-', '.', '_', '/', '#', '&', '\u{00B7}'];

/// One admitted pattern: its bytes and its caller-supplied identifier.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Pattern {
    pub bytes: Vec<u8>,
    pub id: u32,
}

/// One occurrence in a haystack, as `[start, end)` byte offsets plus identifier.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct Occ {
    pub start: usize,
    pub end: usize,
    pub id: u32,
}

/// Oracle-side admission errors. The Dragonfly kernel reports the same categories.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum OracleBuildError {
    EmptyPattern { index: usize },
    DuplicatePattern { index: usize, first: usize },
}

/// Checks the inventory: no empty patterns and no duplicate byte strings.
pub fn validate(patterns: &[Pattern]) -> Result<(), OracleBuildError> {
    let mut first_seen: HashMap<&[u8], usize> = HashMap::new();
    for (index, pattern) in patterns.iter().enumerate() {
        if pattern.bytes.is_empty() {
            return Err(OracleBuildError::EmptyPattern { index });
        }
        if let Some(&first) = first_seen.get(pattern.bytes.as_slice()) {
            return Err(OracleBuildError::DuplicatePattern { index, first });
        }
        first_seen.insert(pattern.bytes.as_slice(), index);
    }
    Ok(())
}

/// Every occurrence, overlapping, in the contract order: end ascending, then length
/// descending, then identifier ascending.
pub fn overlapping(patterns: &[Pattern], text: &[u8]) -> Vec<Occ> {
    let mut out = Vec::new();
    for start in 0..text.len() {
        for pattern in patterns {
            let end = start + pattern.bytes.len();
            if end <= text.len() && text[start..end] == pattern.bytes[..] {
                out.push(Occ {
                    start,
                    end,
                    id: pattern.id,
                });
            }
        }
    }
    out.sort_by_key(|occ| (occ.end, Reverse(occ.end - occ.start), occ.id));
    out
}

/// Leftmost-longest, non-overlapping (contract section 5): repeatedly take the earliest start at
/// or after the resume point, choose the longest pattern at that start, and resume at its end.
pub fn leftmost_longest(patterns: &[Pattern], text: &[u8]) -> Vec<Occ> {
    leftmost_with(patterns, text, Pick::Longest)
}

/// Mutation used only for fault sensitivity: the same leftmost start, but the shortest candidate.
pub fn leftmost_shortest(patterns: &[Pattern], text: &[u8]) -> Vec<Occ> {
    leftmost_with(patterns, text, Pick::Shortest)
}

#[derive(Clone, Copy)]
enum Pick {
    Longest,
    Shortest,
}

fn leftmost_with(patterns: &[Pattern], text: &[u8], pick: Pick) -> Vec<Occ> {
    let mut out = Vec::new();
    let mut resume = 0usize;
    while resume < text.len() {
        let mut selected: Option<Occ> = None;
        'search: for start in resume..text.len() {
            let mut best: Option<Occ> = None;
            for pattern in patterns {
                let end = start + pattern.bytes.len();
                if end <= text.len() && text[start..end] == pattern.bytes[..] {
                    let candidate = Occ {
                        start,
                        end,
                        id: pattern.id,
                    };
                    best = Some(match best {
                        None => candidate,
                        Some(current) => match pick {
                            Pick::Longest if candidate.end > current.end => candidate,
                            Pick::Shortest if candidate.end < current.end => candidate,
                            _ => current,
                        },
                    });
                }
            }
            if let Some(found) = best {
                selected = Some(found);
                break 'search;
            }
        }
        match selected {
            None => break,
            Some(occ) => {
                out.push(occ);
                resume = occ.end;
            }
        }
    }
    out
}

/// Canonical text and its offset table (contract section 3), written independently of the
/// Alex source. `offsets` has `text.len() + 1` entries; the last one is `src.len()`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Canonical {
    pub text: Vec<u8>,
    pub offsets: Vec<usize>,
}

fn lower(c: char) -> char {
    match c {
        '\u{2018}' | '\u{2019}' => '\'',
        '\u{2013}' | '\u{2014}' => '-',
        other => other.to_ascii_lowercase(),
    }
}

/// Contract section 3. Kept characters are ASCII alphanumerics and joiners. Every other
/// character is a separator, and a run of separators collapses to one space. Leading
/// separators and a trailing space are dropped.
pub fn canonicalize(src: &str) -> Canonical {
    let mut text: Vec<u8> = Vec::new();
    let mut offsets: Vec<usize> = Vec::new();
    for (byte_index, c) in src.char_indices() {
        let m = lower(c);
        if m.is_ascii_alphanumeric() || JOINERS.contains(&m) {
            let mut buffer = [0u8; 4];
            for &byte in m.encode_utf8(&mut buffer).as_bytes() {
                text.push(byte);
                offsets.push(byte_index);
            }
        } else if !text.is_empty() && text.last() != Some(&b' ') {
            text.push(b' ');
            offsets.push(byte_index);
        }
    }
    if text.last() == Some(&b' ') {
        text.pop();
        offsets.pop();
    }
    offsets.push(src.len());
    Canonical { text, offsets }
}

/// Source span of a canonical match `[s, e)` (contract section 3).
pub fn source_span(canonical: &Canonical, s: usize, e: usize) -> (usize, usize) {
    (canonical.offsets[s], canonical.offsets[e])
}

/// Offset control: canonicalizing the source span must reproduce exactly the canonical slice.
pub fn span_control(src: &str, canonical: &Canonical, s: usize, e: usize) -> bool {
    let (a, b) = source_span(canonical, s, e);
    canonicalize(&src[a..b]).text == canonical.text[s..e]
}

/// Seeded xorshift64 generator. Deterministic across runs and platforms.
pub struct Rng(u64);

impl Rng {
    pub fn new(seed: u64) -> Self {
        Rng(seed.wrapping_mul(0x9E37_79B9_7F4A_7C15) ^ 0xD1B5_4A32_D192_ED03 | 1)
    }
    pub fn next_u64(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.0 = x;
        x.wrapping_mul(0x2545_F491_4F6C_DD1D)
    }
    pub fn below(&mut self, n: u64) -> u64 {
        self.next_u64() % n
    }
}

/// Generated case for the random suite.
#[derive(Clone, Debug)]
pub struct Case {
    pub seed: u64,
    pub alphabet_name: &'static str,
    pub patterns: Vec<Pattern>,
    pub text: Vec<u8>,
}

/// Random inventory and haystack. Small alphabets give dense overlap, which is where
/// leftmost-longest bugs show up.
pub fn random_case(seed: u64) -> Case {
    let mut rng = Rng::new(seed);
    let (alphabet_name, alphabet): (&'static str, &[u8]) = match rng.below(4) {
        0 => ("ab", b"ab"),
        1 => ("abc", b"abc"),
        2 => ("binary-edge", b"a\x00\xffb"),
        _ => ("lower-space", b"abcdefghij "),
    };
    let pattern_count = 1 + rng.below(14) as usize;
    let mut seen: HashMap<Vec<u8>, ()> = HashMap::new();
    let mut patterns = Vec::new();
    for index in 0..pattern_count {
        let length = 1 + rng.below(9) as usize;
        let bytes: Vec<u8> = (0..length)
            .map(|_| alphabet[rng.below(alphabet.len() as u64) as usize])
            .collect();
        if seen.insert(bytes.clone(), ()).is_none() {
            patterns.push(Pattern {
                bytes,
                id: (index as u32) * 11 + 5,
            });
        }
    }
    let text_length = rng.below(49) as usize;
    let mut text: Vec<u8> = (0..text_length)
        .map(|_| alphabet[rng.below(alphabet.len() as u64) as usize])
        .collect();
    // Plant pattern fragments so that most cases contain matches.
    let plants = rng.below(4) as usize;
    for _ in 0..plants {
        let pattern = &patterns[rng.below(patterns.len() as u64) as usize];
        let at = rng.below((text.len() + 1) as u64) as usize;
        text.splice(at..at, pattern.bytes.iter().copied());
    }
    Case {
        seed,
        alphabet_name,
        patterns,
        text,
    }
}

/// Stable digest of a list of cases, for receipts.
pub fn digest_cases(cases: &[Case]) -> String {
    let mut hasher = blake3::Hasher::new();
    for case in cases {
        hasher.update(&case.seed.to_le_bytes());
        for pattern in &case.patterns {
            hasher.update(&(pattern.bytes.len() as u64).to_le_bytes());
            hasher.update(&pattern.bytes);
            hasher.update(&pattern.id.to_le_bytes());
        }
        hasher.update(&(case.text.len() as u64).to_le_bytes());
        hasher.update(&case.text);
    }
    hasher.finalize().to_hex().to_string()
}

/// First difference between two streams, or `None` when they are identical.
pub fn first_difference(expected: &[Occ], observed: &[Occ]) -> Option<String> {
    if expected == observed {
        return None;
    }
    let limit = expected.len().max(observed.len());
    for index in 0..limit {
        if expected.get(index) != observed.get(index) {
            return Some(format!(
                "index {index}: expected {:?} observed {:?}",
                expected.get(index),
                observed.get(index)
            ));
        }
    }
    Some("length mismatch".to_string())
}

/// Daachorse 0.4.1 (the pinned Alex engine) reference: `LeftmostLongest` with `leftmost_find_iter`.
pub fn daachorse_04_leftmost(patterns: &[Pattern], text: &[u8]) -> Result<Vec<Occ>, String> {
    use daachorse_04::{DoubleArrayAhoCorasickBuilder, MatchKind};
    let bytes: Vec<&[u8]> = patterns.iter().map(|p| p.bytes.as_slice()).collect();
    let automaton = DoubleArrayAhoCorasickBuilder::new()
        .match_kind(MatchKind::LeftmostLongest)
        .build(&bytes)
        .map_err(|e| format!("daachorse 0.4.1 build: {e:?}"))?;
    Ok(automaton
        .leftmost_find_iter(text)
        .map(|m| Occ {
            start: m.start(),
            end: m.end(),
            id: patterns[m.value() as usize].id,
        })
        .collect())
}

/// Daachorse 0.4.1 overlapping reference, sorted into the contract order.
pub fn daachorse_04_overlapping(patterns: &[Pattern], text: &[u8]) -> Result<Vec<Occ>, String> {
    use daachorse_04::{DoubleArrayAhoCorasickBuilder, MatchKind};
    let bytes: Vec<&[u8]> = patterns.iter().map(|p| p.bytes.as_slice()).collect();
    let automaton = DoubleArrayAhoCorasickBuilder::new()
        .match_kind(MatchKind::Standard)
        .build(&bytes)
        .map_err(|e| format!("daachorse 0.4.1 build (standard): {e:?}"))?;
    let mut out: Vec<Occ> = automaton
        .find_overlapping_iter(text)
        .map(|m| Occ {
            start: m.start(),
            end: m.end(),
            id: patterns[m.value() as usize].id,
        })
        .collect();
    out.sort_by_key(|occ| (occ.end, Reverse(occ.end - occ.start), occ.id));
    Ok(out)
}

/// Daachorse 5.1.0 reference (benchmark comparator), leftmost-longest.
pub fn daachorse_50_leftmost(patterns: &[Pattern], text: &[u8]) -> Result<Vec<Occ>, String> {
    use daachorse_50::{DoubleArrayAhoCorasickBuilder, MatchKind};
    let bytes: Vec<&[u8]> = patterns.iter().map(|p| p.bytes.as_slice()).collect();
    let automaton: daachorse_50::DoubleArrayAhoCorasick<u32> = DoubleArrayAhoCorasickBuilder::new()
        .match_kind(MatchKind::LeftmostLongest)
        .build(&bytes)
        .map_err(|e| format!("daachorse 5.1.0 build: {e:?}"))?;
    Ok(automaton
        .leftmost_find_iter(text)
        .map(|m| Occ {
            start: m.start(),
            end: m.end(),
            id: patterns[m.value() as usize].id,
        })
        .collect())
}

#[cfg(test)]
mod self_checks {
    //! Instrument validity: the oracle must reproduce hand-computed answers before its output
    //! can be used as evidence.
    use super::*;

    fn p(bytes: &[u8], id: u32) -> Pattern {
        Pattern {
            bytes: bytes.to_vec(),
            id,
        }
    }

    #[test]
    fn ushers_overlapping_and_leftmost() {
        let patterns = vec![p(b"he", 1), p(b"she", 2), p(b"his", 3), p(b"hers", 4)];
        let text = b"ushers";
        assert_eq!(
            overlapping(&patterns, text),
            vec![
                Occ {
                    start: 1,
                    end: 4,
                    id: 2
                },
                Occ {
                    start: 2,
                    end: 4,
                    id: 1
                },
                Occ {
                    start: 2,
                    end: 6,
                    id: 4
                },
            ]
        );
        assert_eq!(
            leftmost_longest(&patterns, text),
            vec![Occ {
                start: 1,
                end: 4,
                id: 2
            }]
        );
    }

    #[test]
    fn leftmost_prefers_earliest_start_over_earlier_end() {
        // "bc" ends first but starts later; "abcd" starts at 0 and must win.
        let patterns = vec![p(b"bc", 1), p(b"abcd", 2)];
        assert_eq!(
            leftmost_longest(&patterns, b"abcd"),
            vec![Occ {
                start: 0,
                end: 4,
                id: 2
            }]
        );
    }

    #[test]
    fn historical_family_a_aa_aaa_aaaa() {
        let patterns = vec![p(b"a", 1), p(b"aa", 2), p(b"aaa", 3), p(b"aaaa", 4)];
        assert_eq!(
            leftmost_longest(&patterns, b"aaaaaaa"),
            vec![
                Occ {
                    start: 0,
                    end: 4,
                    id: 4
                },
                Occ {
                    start: 4,
                    end: 7,
                    id: 3
                },
            ]
        );
    }

    #[test]
    fn canonical_collapses_and_maps_offsets() {
        let c = canonicalize("a,b");
        assert_eq!(c.text, b"a b");
        assert_eq!(c.offsets, vec![0, 1, 2, 3]);
        assert!(span_control("a,b", &c, 0, 3));
    }

    #[test]
    fn canonical_keeps_middle_dot_as_two_bytes() {
        let c = canonicalize("x\u{00B7}y");
        assert_eq!(c.text, "x\u{00B7}y".as_bytes());
        assert_eq!(c.offsets.len(), c.text.len() + 1);
    }

    #[test]
    fn validation_rejects_empty_and_duplicate() {
        assert_eq!(
            validate(&[p(b"", 1)]),
            Err(OracleBuildError::EmptyPattern { index: 0 })
        );
        assert_eq!(
            validate(&[p(b"ab", 1), p(b"ab", 2)]),
            Err(OracleBuildError::DuplicatePattern { index: 1, first: 0 })
        );
    }
}
