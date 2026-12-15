//! Deterministic workload generators for DA-03.
//!
//! The inventories are Alex-shaped synthetic surfaces. No upstream lexicon and no consumer data
//! are used, so every measured workload is labelled synthetic in the DA-03 reports. Every
//! generator is seeded and reproduces its output exactly.

use std::collections::HashSet;

/// SplitMix64: deterministic and dependency-free.
#[derive(Clone, Debug)]
pub struct Rng(u64);

impl Rng {
    pub fn new(seed: u64) -> Self {
        Rng(seed ^ 0x9E37_79B9_7F4A_7C15)
    }

    pub fn next_u64(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }

    /// Integer in `0..n` for `n > 0`. Modulo bias is irrelevant for workload synthesis.
    pub fn below(&mut self, n: usize) -> usize {
        (self.next_u64() % n as u64) as usize
    }

    /// Integer in the inclusive range `lo..=hi`.
    pub fn range(&mut self, lo: usize, hi: usize) -> usize {
        lo + self.below(hi - lo + 1)
    }

    /// True with probability `per_mille / 1000`.
    pub fn chance(&mut self, per_mille: usize) -> bool {
        self.below(1000) < per_mille
    }

    pub fn pick<'a, T>(&mut self, xs: &'a [T]) -> &'a T {
        &xs[self.below(xs.len())]
    }
}

const CONSONANTS: &[u8] = b"bcdfghjklmnprstvwz";
const VOWELS: &[u8] = b"aeiou";
const SUFFIXES: &[&str] = &[
    "", "s", "ing", "tion", "ware", " corp", " inc", "-ltd", " systems", " group", "er", "ism",
];
const MULTI: &[&str] = &[
    "a", "e", "i", "o", "n", "r", "s", "t", "é", "ß", "ü", "ñ", "ø", "ç", "日", "本", "語", "Ω", "ж",
    "ł", "ő",
];
const RARE: &[u8] = b"qxzjkvw";

fn syllable_word(rng: &mut Rng, syllables: usize) -> Vec<u8> {
    let mut w = Vec::with_capacity(syllables * 3);
    for _ in 0..syllables {
        w.push(*rng.pick(CONSONANTS));
        w.push(*rng.pick(VOWELS));
        if rng.chance(400) {
            w.push(*rng.pick(CONSONANTS));
        }
    }
    w
}

/// Inventory families. Each drives one or more workloads.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Family {
    /// Ordinary lexical surfaces: words and short phrases (W0, W1, W2).
    Lexical,
    /// Shared stems with common suffixes (W3).
    SharedPrefix,
    /// UTF-8 surfaces with multi-byte characters (W4).
    Multilingual,
    /// Long runs of repeated characters over a small alphabet (W5).
    Repeats,
}

impl Family {
    pub fn label(self) -> &'static str {
        match self {
            Family::Lexical => "lexical",
            Family::SharedPrefix => "shared-prefix",
            Family::Multilingual => "multilingual",
            Family::Repeats => "repeats",
        }
    }
}

/// Generates `count` distinct surfaces (each 1..=256 bytes) for `family`. Deterministic in `seed`.
pub fn inventory(family: Family, count: usize, seed: u64) -> Vec<Vec<u8>> {
    let mut rng = Rng::new(seed ^ ((family as u64) + 1).wrapping_mul(0x517C_C1B7_2722_0A95));
    let stems: Vec<Vec<u8>> = (0..(count / 20).max(8))
        .map(|_| syllable_word(&mut rng, 2))
        .collect();
    let mut seen: HashSet<Vec<u8>> = HashSet::with_capacity(count * 2);
    let mut out: Vec<Vec<u8>> = Vec::with_capacity(count);
    let budget = count.saturating_mul(100).max(10_000);
    let mut attempts = 0usize;
    while out.len() < count {
        attempts += 1;
        assert!(
            attempts <= budget,
            "inventory generation exhausted for {}",
            family.label()
        );
        let s = match family {
            Family::Lexical => lexical(&mut rng),
            Family::SharedPrefix => shared_prefix(&mut rng, &stems),
            Family::Multilingual => multilingual(&mut rng),
            Family::Repeats => repeats(&mut rng),
        };
        if s.is_empty() || s.len() > 256 {
            continue;
        }
        if seen.insert(s.clone()) {
            out.push(s);
        }
    }
    out
}

fn lexical(rng: &mut Rng) -> Vec<u8> {
    let words = if rng.chance(250) { rng.range(2, 3) } else { 1 };
    let mut s = Vec::new();
    for i in 0..words {
        if i > 0 {
            s.push(if rng.chance(100) { b'-' } else { b' ' });
        }
        let syl = rng.range(1, 4);
        s.extend(syllable_word(rng, syl));
    }
    s
}

fn shared_prefix(rng: &mut Rng, stems: &[Vec<u8>]) -> Vec<u8> {
    let mut s = rng.pick(stems).clone();
    if rng.chance(300) {
        s.push(b' ');
        s.extend(syllable_word(rng, 1));
    }
    s.extend_from_slice(rng.pick(SUFFIXES).as_bytes());
    s
}

fn multilingual(rng: &mut Rng) -> Vec<u8> {
    let n = rng.range(2, 12);
    let mut s = String::new();
    for _ in 0..n {
        s.push_str(rng.pick(MULTI));
    }
    if rng.chance(200) {
        s.push(' ');
        s.push_str(rng.pick(MULTI));
    }
    s.into_bytes()
}

fn repeats(rng: &mut Rng) -> Vec<u8> {
    let runs = rng.range(1, 4);
    let mut s = Vec::new();
    for _ in 0..runs {
        let c = if rng.chance(500) { b'a' } else { b'b' };
        let len = rng.range(8, 64);
        s.extend(std::iter::repeat(c).take(len));
    }
    s
}

/// Workloads of the DA-03 matrix (directive section 51). W6 to W8 belong to DA-04 and DA-05.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Workload {
    /// Ordinary lexical recognition: lexical filler with surfaces at 5% of tokens.
    W0,
    /// Sparse matches in irrelevant input: rare-letter filler, surfaces at 0.1% of tokens.
    W1,
    /// Dense recognition output: concatenated surfaces with overlapping starts.
    W2,
    /// Shared prefixes and suffix inheritance: shared-prefix inventory with W0-style filler.
    W3,
    /// Multilingual UTF-8 and mixed bytes: multilingual filler.
    W4,
    /// Adversarial repeated characters: run filler with surfaces at 0.5% of tokens.
    W5,
}

impl Workload {
    pub const ALL: [Workload; 6] = [
        Workload::W0,
        Workload::W1,
        Workload::W2,
        Workload::W3,
        Workload::W4,
        Workload::W5,
    ];

    pub fn label(self) -> &'static str {
        match self {
            Workload::W0 => "W0-ordinary-lexical",
            Workload::W1 => "W1-sparse-irrelevant",
            Workload::W2 => "W2-dense-output",
            Workload::W3 => "W3-shared-prefix",
            Workload::W4 => "W4-multilingual",
            Workload::W5 => "W5-adversarial-repeats",
        }
    }

    pub fn family(self) -> Family {
        match self {
            Workload::W0 | Workload::W1 | Workload::W2 => Family::Lexical,
            Workload::W3 => Family::SharedPrefix,
            Workload::W4 => Family::Multilingual,
            Workload::W5 => Family::Repeats,
        }
    }
}

#[derive(Clone, Copy)]
enum Filler {
    Syllables,
    Rare,
    Multilingual,
    Runs,
}

/// Text of approximately `bytes` bytes for `w`. `inv` must be the inventory of `w.family()`.
/// The text is truncated to exactly `bytes`, which may split a multi-byte character. That is
/// intentional: the engines are byte engines, and the workload is a byte stream.
pub fn workload_text(w: Workload, inv: &[Vec<u8>], bytes: usize, seed: u64) -> Vec<u8> {
    let mut rng = Rng::new(seed ^ 0xA5A5_5A5A ^ (w as u64).wrapping_mul(0x9E37));
    match w {
        Workload::W0 | Workload::W3 => compose(inv, bytes, 50, Filler::Syllables, &mut rng),
        Workload::W1 => compose(inv, bytes, 1, Filler::Rare, &mut rng),
        Workload::W2 => compose_dense(inv, bytes, &mut rng),
        Workload::W4 => compose(inv, bytes, 50, Filler::Multilingual, &mut rng),
        Workload::W5 => compose(inv, bytes, 5, Filler::Runs, &mut rng),
    }
}

fn compose(
    inv: &[Vec<u8>],
    bytes: usize,
    per_mille: usize,
    filler: Filler,
    rng: &mut Rng,
) -> Vec<u8> {
    let mut out = Vec::with_capacity(bytes + 512);
    while out.len() < bytes {
        if rng.chance(per_mille) {
            out.extend_from_slice(rng.pick(inv));
        } else {
            push_filler(filler, rng, &mut out);
        }
        out.push(b' ');
    }
    out.truncate(bytes);
    out
}

fn push_filler(filler: Filler, rng: &mut Rng, out: &mut Vec<u8>) {
    match filler {
        Filler::Syllables => {
            let n = rng.range(1, 3);
            out.extend(syllable_word(rng, n));
        }
        Filler::Rare => {
            let n = rng.range(2, 6);
            for _ in 0..n {
                out.push(*rng.pick(RARE));
            }
        }
        Filler::Multilingual => {
            let n = rng.range(1, 4);
            for _ in 0..n {
                out.extend_from_slice(rng.pick(MULTI).as_bytes());
            }
        }
        Filler::Runs => {
            let c = if rng.chance(500) { b'a' } else { b'b' };
            let n = rng.range(1, 300);
            out.extend(std::iter::repeat(c).take(n));
        }
    }
}

fn compose_dense(inv: &[Vec<u8>], bytes: usize, rng: &mut Rng) -> Vec<u8> {
    let mut out = Vec::with_capacity(bytes + 512);
    while out.len() < bytes {
        let s = rng.pick(inv);
        let skip = if rng.chance(500) {
            rng.below(s.len().min(4))
        } else {
            0
        };
        out.extend_from_slice(&s[skip..]);
    }
    out.truncate(bytes);
    out
}
