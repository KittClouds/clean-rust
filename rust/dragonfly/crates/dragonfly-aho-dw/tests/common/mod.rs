#![allow(dead_code)]
//! Independent parity: the kernel against a direct-comparison reference over seeded corpora.
//!
//! The reference compares bytes at every start. It builds no trie, failure link, slot or chain, so it
//! shares no code with the kernel. The heavy oracle (`dragonfly-oracle`) is used in the DW harness.

use dragonfly_aho_dw::{Automaton, Limits, Match, Pattern};

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct Occ {
    pub start: usize,
    pub end: usize,
    pub id: u32,
}

/// Every occurrence in contract order: end ascending, then length descending, then identifier.
pub fn reference_overlapping(patterns: &[(Vec<u8>, u32)], text: &[u8]) -> Vec<Occ> {
    let mut out = Vec::new();
    for (bytes, id) in patterns {
        for start in 0..text.len() {
            if text[start..].starts_with(bytes) {
                out.push(Occ {
                    start,
                    end: start + bytes.len(),
                    id: *id,
                });
            }
        }
    }
    out.sort_by(|a, b| {
        a.end
            .cmp(&b.end)
            .then((b.end - b.start).cmp(&(a.end - a.start)))
            .then(a.id.cmp(&b.id))
    });
    out
}

/// Leftmost-longest: repeatedly the earliest start at or after the resume point, the longest pattern
/// there, then resume at its exclusive end.
pub fn reference_leftmost(patterns: &[(Vec<u8>, u32)], text: &[u8]) -> Vec<Occ> {
    let mut out = Vec::new();
    let mut resume = 0usize;
    while resume < text.len() {
        let mut found: Option<Occ> = None;
        for start in resume..text.len() {
            let mut longest: Option<(usize, u32)> = None;
            for (bytes, id) in patterns {
                if text[start..].starts_with(bytes) {
                    match longest {
                        Some((len, _)) if len >= bytes.len() => {}
                        _ => longest = Some((bytes.len(), *id)),
                    }
                }
            }
            if let Some((len, id)) = longest {
                found = Some(Occ {
                    start,
                    end: start + len,
                    id,
                });
                break;
            }
        }
        match found {
            Some(occ) => {
                resume = occ.end;
                out.push(occ);
            }
            None => break,
        }
    }
    out
}

pub struct Rng(pub u64);

impl Rng {
    pub fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }
    pub fn below(&mut self, n: usize) -> usize {
        (self.next() % n as u64) as usize
    }
}

pub fn random_bytes(rng: &mut Rng, alphabet: &[u8], len: usize) -> Vec<u8> {
    (0..len)
        .map(|_| alphabet[rng.below(alphabet.len())])
        .collect()
}

/// Distinct patterns with distinct identifiers, up to `count` of them.
pub fn random_inventory(
    rng: &mut Rng,
    alphabet: &[u8],
    count: usize,
    max_len: usize,
) -> Vec<(Vec<u8>, u32)> {
    let mut seen = std::collections::HashSet::new();
    let mut out = Vec::new();
    let mut attempts = 0;
    while out.len() < count && attempts < count * 50 {
        attempts += 1;
        let len = 1 + rng.below(max_len);
        let bytes = random_bytes(rng, alphabet, len);
        if seen.insert(bytes.clone()) {
            let id = out.len() as u32 + 1;
            out.push((bytes, id));
        }
    }
    out
}

pub fn kernel_overlapping(a: &Automaton, text: &[u8]) -> Vec<Occ> {
    a.collect_overlapping(text)
        .expect("scan")
        .into_iter()
        .map(|m: Match| Occ {
            start: m.start as usize,
            end: m.end as usize,
            id: m.id,
        })
        .collect()
}

pub fn kernel_leftmost(a: &Automaton, text: &[u8]) -> Vec<Occ> {
    a.collect_leftmost(text)
        .expect("scan")
        .into_iter()
        .map(|m: Match| Occ {
            start: m.start as usize,
            end: m.end as usize,
            id: m.id,
        })
        .collect()
}

pub fn check_case(patterns: &[(Vec<u8>, u32)], text: &[u8], label: &str) {
    let refs: Vec<Pattern<'_>> = patterns
        .iter()
        .map(|(bytes, id)| Pattern { bytes, id: *id })
        .collect();
    let a = Automaton::build(&refs, Limits::ENVELOPE).expect("build");
    assert_eq!(
        kernel_overlapping(&a, text),
        reference_overlapping(patterns, text),
        "overlapping mismatch: {label}"
    );
    assert_eq!(
        kernel_leftmost(&a, text),
        reference_leftmost(patterns, text),
        "leftmost mismatch: {label}"
    );
}
