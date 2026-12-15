//! Independent oracle and shared verification batteries (DL-00 section 14).
//!
//! Written from the definitions, not from the kernel: a full-matrix dynamic program with no
//! band, no clipping and no pruning, over Unicode scalar slices. The batteries take the
//! implementation under test as a function argument, so the same checks run from the
//! integration tests and from the fault-injection unit tests. Standard library only.

#![allow(dead_code)]

/// The distance family under test.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    /// Insertion, deletion and substitution, each costing one.
    Levenshtein,
    /// Optimal String Alignment: the above plus restricted adjacent transposition.
    Osa,
}

/// Both families, in a fixed order.
pub const KINDS: [Kind; 2] = [Kind::Levenshtein, Kind::Osa];

/// Unbounded full-matrix distance. Rows index the text and columns index the query. Slices
/// are zero-based, so `q[j - 1]` is compared with column `j` and `t[i - 1]` with row `i`.
pub fn full_distance(kind: Kind, q: &[char], t: &[char]) -> usize {
    let (n, m) = (q.len(), t.len());
    let mut d = vec![vec![0usize; n + 1]; m + 1];
    for (j, cell) in d[0].iter_mut().enumerate() {
        *cell = j;
    }
    for i in 1..=m {
        d[i][0] = i;
        for j in 1..=n {
            let cost = usize::from(t[i - 1] != q[j - 1]);
            let mut best = (d[i - 1][j] + 1)
                .min(d[i][j - 1] + 1)
                .min(d[i - 1][j - 1] + cost);
            if kind == Kind::Osa && i >= 2 && j >= 2 && t[i - 1] == q[j - 2] && t[i - 2] == q[j - 1]
            {
                best = best.min(d[i - 2][j - 2] + 1);
            }
            d[i][j] = best;
        }
    }
    d[m][n]
}

/// The expected verdict at radius `k`: `Some(distance)` exactly when the distance is within `k`.
pub fn bounded(kind: Kind, q: &[char], t: &[char], k: u8) -> Option<u8> {
    let d = full_distance(kind, q, t);
    if d <= usize::from(k) {
        Some(d as u8)
    } else {
        None
    }
}

/// Every string over `alphabet` of length at most `max_len`, including the empty string.
pub fn strings_over(alphabet: &[char], max_len: usize) -> Vec<String> {
    let mut all = vec![String::new()];
    let mut frontier = vec![String::new()];
    for _ in 0..max_len {
        let mut next = Vec::with_capacity(frontier.len() * alphabet.len());
        for s in &frontier {
            for &c in alphabet {
                let mut grown = s.clone();
                grown.push(c);
                next.push(grown);
            }
        }
        all.extend(next.iter().cloned());
        frontier = next;
    }
    all
}

/// Every byte sequence over `alphabet` of length at most `max_len`, including the empty sequence.
pub fn sequences_over(alphabet: &[u8], max_len: usize) -> Vec<Vec<u8>> {
    let mut all = vec![Vec::new()];
    let mut frontier: Vec<Vec<u8>> = vec![Vec::new()];
    for _ in 0..max_len {
        let mut next = Vec::with_capacity(frontier.len() * alphabet.len());
        for s in &frontier {
            for &b in alphabet {
                let mut grown = s.clone();
                grown.push(b);
                next.push(grown);
            }
        }
        all.extend(next.iter().cloned());
        frontier = next;
    }
    all
}

/// Every byte sequence of length at most `max_len`, including the empty sequence.
pub fn all_byte_sequences(max_len: usize) -> Vec<Vec<u8>> {
    let mut all = vec![Vec::new()];
    let mut frontier = vec![Vec::new()];
    for _ in 0..max_len {
        let mut next = Vec::with_capacity(frontier.len() * 256);
        for s in &frontier {
            for b in 0..=255u8 {
                let mut grown = s.clone();
                grown.push(b);
                next.push(grown);
            }
        }
        all.extend(next.iter().cloned());
        frontier = next;
    }
    all
}

/// A small deterministic generator (xorshift64). The seed must be non-zero.
pub struct Rng(u64);

impl Rng {
    /// Creates a generator from a non-zero seed.
    pub fn new(seed: u64) -> Self {
        Rng(seed)
    }

    /// The next 64-bit value.
    pub fn next_u64(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.0 = x;
        x
    }

    /// A value in `0..bound`.
    pub fn below(&mut self, bound: usize) -> usize {
        (self.next_u64() % bound as u64) as usize
    }
}

fn random_chars(rng: &mut Rng, alphabet: &[char], max_len: usize) -> Vec<char> {
    let len = rng.below(max_len + 1);
    (0..len)
        .map(|_| alphabet[rng.below(alphabet.len())])
        .collect()
}

/// `base` with up to three random edits, so that many generated pairs are near matches.
fn mutate(rng: &mut Rng, base: &[char], alphabet: &[char]) -> Vec<char> {
    let mut out = base.to_vec();
    for _ in 0..rng.below(4) {
        match rng.below(3) {
            0 => {
                let at = rng.below(out.len() + 1);
                out.insert(at, alphabet[rng.below(alphabet.len())]);
            }
            1 if !out.is_empty() => {
                let at = rng.below(out.len());
                out.remove(at);
            }
            _ if out.len() >= 2 => {
                let at = rng.below(out.len() - 1);
                out.swap(at, at + 1);
            }
            _ => {}
        }
    }
    out
}

/// The implementation under test: `(kind, query, text, k) -> verdict`.
pub type DistanceFn<'a> = dyn Fn(Kind, &str, &str, u8) -> Option<u8> + 'a;

/// The implementation under test: `(kind, query, prefix, k) -> viable`.
pub type ViabilityFn<'a> = dyn Fn(Kind, &str, &str, u8) -> bool + 'a;

/// The implementation under test: `(kind, query, key bytes, k) -> verdict`.
pub type BytesFn<'a> = dyn Fn(Kind, &str, &[u8], u8) -> Option<u8> + 'a;

fn compare_distance(
    dist: &DistanceFn<'_>,
    kind: Kind,
    q: &str,
    t: &str,
    qc: &[char],
    tc: &[char],
    k: u8,
) -> Result<(), String> {
    let expected = bounded(kind, qc, tc, k);
    let got = dist(kind, q, t, k);
    if got == expected {
        Ok(())
    } else {
        Err(format!(
            "{kind:?} k={k} query={q:?} text={t:?}: expected {expected:?}, got {got:?}"
        ))
    }
}

/// Every ordered pair drawn from `strings`, for both families and every radius.
fn check_all_pairs(dist: &DistanceFn<'_>, strings: &[String]) -> Result<(), String> {
    for kind in KINDS {
        for k in 0..=2u8 {
            for q in strings {
                let qc: Vec<char> = q.chars().collect();
                for t in strings {
                    let tc: Vec<char> = t.chars().collect();
                    compare_distance(dist, kind, q, t, &qc, &tc, k)?;
                }
            }
        }
    }
    Ok(())
}

/// Exhaustive `{a,b}` up to length five, exhaustive `{a,b,c}` up to length four, the composed
/// and decomposed forms of one letter, then seeded mixed-scalar pairs and seeded long pairs,
/// at every radius and both families.
pub fn check_distance(dist: &DistanceFn<'_>) -> Result<(), String> {
    check_all_pairs(dist, &strings_over(&['a', 'b'], 5))?;
    check_all_pairs(dist, &strings_over(&['a', 'b', 'c'], 4))?;
    // U+00E9 is a distinct scalar from `e` followed by U+0301. Neither is normalized here.
    check_all_pairs(dist, &strings_over(&['e', '\u{301}', '\u{e9}'], 3))?;

    let alphabet = ['a', 'b', '\u{e9}', '\u{20ac}', '\u{1f600}'];
    let mut rng = Rng::new(0x5EED_0001);
    for _ in 0..3000 {
        let qc = random_chars(&mut rng, &alphabet, 8);
        let tc = random_chars(&mut rng, &alphabet, 8);
        let q: String = qc.iter().collect();
        let t: String = tc.iter().collect();
        for kind in KINDS {
            for k in 0..=2u8 {
                compare_distance(dist, kind, &q, &t, &qc, &tc, k)?;
            }
        }
    }

    // Seeded long cases: queries up to 32 scalars, texts a few edits away from the query.
    let mut rng = Rng::new(0x5EED_0003);
    for _ in 0..400 {
        let qc = random_chars(&mut rng, &alphabet, 32);
        let tc = mutate(&mut rng, &qc, &alphabet);
        let q: String = qc.iter().collect();
        let t: String = tc.iter().collect();
        for kind in KINDS {
            for k in 0..=2u8 {
                compare_distance(dist, kind, &q, &t, &qc, &tc, k)?;
            }
        }
    }
    Ok(())
}

/// Conservative pruning: whenever some non-empty continuation of `prefix` is admitted within
/// `k`, the implementation must report the prefix viable. The oracle enumerates continuations
/// over the query's own scalars plus one non-query scalar, which is sufficient because the
/// recurrence compares text scalars only with query scalars.
pub fn check_viability(viable: &ViabilityFn<'_>) -> Result<(), String> {
    let queries = strings_over(&['a', 'b'], 3);
    let prefixes = strings_over(&['a', 'b', 'c'], 3);
    for kind in KINDS {
        for k in 0..=2u8 {
            for q in &queries {
                let qc: Vec<char> = q.chars().collect();
                let mut alphabet = qc.clone();
                alphabet.push('z');
                alphabet.sort_unstable();
                alphabet.dedup();
                let suffixes: Vec<Vec<char>> = strings_over(&alphabet, qc.len() + usize::from(k))
                    .into_iter()
                    .filter(|s| !s.is_empty())
                    .map(|s| s.chars().collect())
                    .collect();
                for p in &prefixes {
                    let pc: Vec<char> = p.chars().collect();
                    let reachable = suffixes.iter().any(|s| {
                        let mut text = pc.clone();
                        text.extend_from_slice(s);
                        full_distance(kind, &qc, &text) <= usize::from(k)
                    });
                    if reachable && !viable(kind, q, p, k) {
                        return Err(format!(
                            "{kind:?} k={k} query={q:?} prefix={p:?}: an admitted continuation exists but the prefix was pruned"
                        ));
                    }
                }
            }
        }
    }
    Ok(())
}

fn compare_bytes(
    dist: &BytesFn<'_>,
    kind: Kind,
    q: &str,
    qc: &[char],
    key: &[u8],
    k: u8,
) -> Result<(), String> {
    let expected = match std::str::from_utf8(key) {
        Ok(text) => {
            let tc: Vec<char> = text.chars().collect();
            bounded(kind, qc, &tc, k)
        }
        Err(_) => None,
    };
    let got = dist(kind, q, key, k);
    if got == expected {
        Ok(())
    } else {
        Err(format!(
            "{kind:?} k={k} query={q:?} key={key:02X?}: expected {expected:?}, got {got:?}"
        ))
    }
}

/// The byte adapter against scalar semantics. Every sequence of length at most two. Every
/// sequence of length one to four over bytes that probe each boundary of the RFC 3629 table.
/// Every three-byte sequence with a three-byte lead against `"€"`. Seeded four-byte sequences.
/// A key is admitted exactly when `str::from_utf8` accepts it and the scalars are admitted.
pub fn check_bytes(dist: &BytesFn<'_>) -> Result<(), String> {
    let short = all_byte_sequences(2);
    for q in ["", "\u{e9}"] {
        let qc: Vec<char> = q.chars().collect();
        for kind in KINDS {
            for k in [1u8, 2] {
                for key in &short {
                    compare_bytes(dist, kind, q, &qc, key, k)?;
                }
            }
        }
    }

    // ASCII, the continuation limits, overlong leads, surrogate leads and out-of-range leads.
    const INTERESTING: [u8; 21] = [
        0x41, 0x80, 0x8F, 0x90, 0x9F, 0xA0, 0xBF, 0xC0, 0xC1, 0xC2, 0xDF, 0xE0, 0xE1, 0xEC, 0xED,
        0xEF, 0xF0, 0xF1, 0xF4, 0xF5, 0xFF,
    ];
    let probes = sequences_over(&INTERESTING, 4);
    for q in ["", "\u{e9}", "\u{1f600}a"] {
        let qc: Vec<char> = q.chars().collect();
        for kind in KINDS {
            for key in &probes {
                compare_bytes(dist, kind, q, &qc, key, 2)?;
            }
        }
    }

    let euro = "\u{20ac}";
    let euro_chars: Vec<char> = euro.chars().collect();
    for lead in 0xE0u8..=0xEF {
        for b1 in 0..=255u8 {
            for b2 in 0..=255u8 {
                compare_bytes(dist, Kind::Osa, euro, &euro_chars, &[lead, b1, b2], 0)?;
            }
        }
    }
    let four = "\u{1f600}a";
    let four_chars: Vec<char> = four.chars().collect();
    let mut rng = Rng::new(0x5EED_0002);
    for _ in 0..20_000 {
        let key = [
            0xF0 + rng.below(5) as u8,
            rng.next_u64() as u8,
            rng.next_u64() as u8,
            rng.next_u64() as u8,
        ];
        for kind in KINDS {
            compare_bytes(dist, kind, four, &four_chars, &key, 2)?;
        }
    }
    Ok(())
}
