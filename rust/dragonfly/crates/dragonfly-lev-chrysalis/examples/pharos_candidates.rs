//! Pharos-oriented candidate selection (DL-00 section 8).
//!
//! The consumer owns anchor construction, scope eligibility and the three selection priorities.
//! The kernel supplies the legacy admission rule and the edit distance. Tokens are assumed to be
//! normalized already. Scope eligibility here is a simple rule: an entry is eligible when its scope
//! is `global` or equals the query scope.
//!
//! - Demonstration: `cargo run -p dragonfly-lev-chrysalis --example pharos_candidates`
//! - Comparison with a transcription of the legacy selection:
//!   `cargo test -p dragonfly-lev-chrysalis --example pharos_candidates`

use std::collections::BTreeMap;
use std::error::Error;

use dragonfly_lev::alex_profile::{admit, Admission};
use dragonfly_lev::{Policy, Radius};
use dragonfly_lev_chrysalis::{ApproximateDictionary, Limits, Query, Status};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Entry {
    pub id: u32,
    pub scope: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Source {
    UniqueToken,
    ExactAnchor,
    ApproximateAnchor,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Selection {
    pub source: Source,
    pub confidence: f64,
    pub anchor: String,
    pub entry_ids: Vec<u32>,
}

fn eligible(entry: &Entry, scope: &str) -> bool {
    entry.scope == "global" || entry.scope == scope
}

fn eligible_ids(entries: &[Entry], scope: &str) -> Vec<u32> {
    entries
        .iter()
        .filter(|entry| eligible(entry, scope))
        .map(|entry| entry.id)
        .collect()
}

/// Unique tokens, and anchors held both as entry lists and in a dictionary for approximate lookup.
pub struct AnchorIndex {
    unique: BTreeMap<String, Entry>,
    anchors: ApproximateDictionary,
    anchor_entries: Vec<(String, Vec<Entry>)>,
}

impl AnchorIndex {
    pub fn build(
        unique: BTreeMap<String, Entry>,
        anchors: BTreeMap<String, Vec<Entry>>,
    ) -> Result<Self, Box<dyn Error>> {
        let anchor_entries: Vec<(String, Vec<Entry>)> = anchors.into_iter().collect();
        let dictionary = ApproximateDictionary::new()?;
        // The dictionary value is the position of the anchor's entry list.
        dictionary.insert_all(
            anchor_entries
                .iter()
                .enumerate()
                .map(|(index, (anchor, _))| (anchor.as_str(), index as u64)),
        )?;
        Ok(Self {
            unique,
            anchors: dictionary,
            anchor_entries,
        })
    }

    /// Selects the candidate for `token` in `scope`, in the legacy priority order.
    ///
    /// `Err` means the legacy profile cannot decide this input, for example a non-exact candidate
    /// longer than 32 scalars. It is reported, never treated as no match.
    pub fn select(&self, token: &str, scope: &str) -> Result<Option<Selection>, Box<dyn Error>> {
        // 1. An exact unique token with an eligible scope.
        if let Some(entry) = self.unique.get(token) {
            if eligible(entry, scope) {
                return Ok(Some(Selection {
                    source: Source::UniqueToken,
                    confidence: 0.92,
                    anchor: token.to_owned(),
                    entry_ids: vec![entry.id],
                }));
            }
        }

        // 2. An exact anchor with at least one eligible entry.
        if let Some(index) = self.anchors.get(token)? {
            let (anchor, entries) = &self.anchor_entries[index as usize];
            let ids = eligible_ids(entries, scope);
            if !ids.is_empty() {
                return Ok(Some(Selection {
                    source: Source::ExactAnchor,
                    confidence: 0.90,
                    anchor: anchor.clone(),
                    entry_ids: ids,
                }));
            }
        }

        // 3. The first approximate anchor in key order with an eligible entry. The dictionary
        // supplies a superset at radius two, and the legacy admission rule decides each candidate.
        let found = self.anchors.search(
            Query {
                text: token,
                policy: Policy::Osa,
                radius: Radius::TWO,
            },
            Limits::ENVELOPE,
        )?;
        if found.status != Status::Complete {
            return Err(format!("candidate set for {token:?} is {:?}", found.status).into());
        }
        for m in found.matches {
            match admit(token, &m.key)? {
                Admission::Rejected => continue,
                Admission::Exact | Admission::Approximate { .. } => {}
            }
            let (anchor, entries) = &self.anchor_entries[m.value as usize];
            let ids = eligible_ids(entries, scope);
            if !ids.is_empty() {
                return Ok(Some(Selection {
                    source: Source::ApproximateAnchor,
                    confidence: 0.82,
                    anchor: anchor.clone(),
                    entry_ids: ids,
                }));
            }
        }
        Ok(None)
    }
}

fn demo_index() -> Result<AnchorIndex, Box<dyn Error>> {
    let mut unique = BTreeMap::new();
    unique.insert(
        "harbor".to_owned(),
        Entry {
            id: 1,
            scope: "global".into(),
        },
    );
    let mut anchors = BTreeMap::new();
    anchors.insert(
        "lantern".to_owned(),
        vec![Entry {
            id: 2,
            scope: "global".into(),
        }],
    );
    anchors.insert(
        "lanterns".to_owned(),
        vec![Entry {
            id: 3,
            scope: "series-b".into(),
        }],
    );
    anchors.insert(
        "marigold".to_owned(),
        vec![Entry {
            id: 4,
            scope: "series-a".into(),
        }],
    );
    AnchorIndex::build(unique, anchors)
}

fn main() -> Result<(), Box<dyn Error>> {
    let index = demo_index()?;
    let cases = [
        ("harbor", "series-a"),
        ("lantern", "series-a"),
        ("lanten", "series-a"),
        ("lantren", "series-b"),
        ("marigld", "series-a"),
        ("marigld", "series-b"),
        ("zebra", "global"),
    ];
    for (token, scope) in cases {
        match index.select(token, scope) {
            Ok(Some(s)) => println!(
                "{token:<9} {scope:<9} -> {:?} at {:.2}, anchor {:?}, entries {:?}",
                s.source, s.confidence, s.anchor, s.entry_ids
            ),
            Ok(None) => println!("{token:<9} {scope:<9} -> no candidate"),
            Err(e) => println!("{token:<9} {scope:<9} -> refused: {e}"),
        }
    }

    // A non-exact candidate above 32 scalars is refused explicitly, never silently rejected.
    let mut long_anchor = BTreeMap::new();
    long_anchor.insert(
        "a".repeat(33),
        vec![Entry {
            id: 9,
            scope: "global".into(),
        }],
    );
    let refusal = AnchorIndex::build(BTreeMap::new(), long_anchor)?;
    match refusal.select(&"a".repeat(31), "global") {
        Ok(found) => println!("31-scalar token against a 33-scalar anchor -> {found:?}"),
        Err(e) => println!("31-scalar token against a 33-scalar anchor -> refused: {e}"),
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The legacy `dl_within` from `phoenix-alex/src/fuzzy.rs`, transcribed. Inputs stay within
    /// 32 scalars, where the legacy path and the profile agree.
    fn legacy_dl_within(a: &str, b: &str, max: usize) -> bool {
        if a == b {
            return true;
        }
        let a_chars: Vec<char> = a.chars().collect();
        let b_chars: Vec<char> = b.chars().collect();
        let (la, lb) = (a_chars.len(), b_chars.len());
        if la.abs_diff(lb) > max || la > 32 || lb > 32 {
            return false;
        }
        let mut dp = vec![vec![0usize; lb + 1]; la + 1];
        for (i, row) in dp.iter_mut().enumerate() {
            row[0] = i;
        }
        for j in 0..=lb {
            dp[0][j] = j;
        }
        for i in 1..=la {
            let mut row_min = usize::MAX;
            for j in 1..=lb {
                let cost = usize::from(a_chars[i - 1] != b_chars[j - 1]);
                let mut value = (dp[i - 1][j] + 1)
                    .min(dp[i][j - 1] + 1)
                    .min(dp[i - 1][j - 1] + cost);
                if i > 1
                    && j > 1
                    && a_chars[i - 1] == b_chars[j - 2]
                    && a_chars[i - 2] == b_chars[j - 1]
                {
                    value = value.min(dp[i - 2][j - 2] + 1);
                }
                dp[i][j] = value;
                row_min = row_min.min(value);
            }
            if row_min > max {
                return false;
            }
        }
        dp[la][lb] <= max
    }

    /// The legacy `tok_match` from `phoenix-alex/src/fuzzy.rs`, transcribed.
    fn legacy_tok_match(a: &str, b: &str) -> bool {
        if a == b {
            return true;
        }
        if a.len() < 4 || b.len() < 4 {
            return false;
        }
        if a.chars().next() != b.chars().next() {
            return false;
        }
        let max = if a.len().max(b.len()) <= 5 { 1 } else { 2 };
        legacy_dl_within(a, b, max)
    }

    /// The legacy `find_matching_anchors` followed by `fuzzy_anchor`, transcribed.
    fn legacy_select(
        unique: &BTreeMap<String, Entry>,
        anchors: &BTreeMap<String, Vec<Entry>>,
        token: &str,
        scope: &str,
    ) -> Option<(Source, f64, String, Vec<u32>)> {
        if let Some(entry) = unique.get(token) {
            if eligible(entry, scope) {
                return Some((Source::UniqueToken, 0.92, token.to_owned(), vec![entry.id]));
            }
        }
        if let Some(entries) = anchors.get(token) {
            let ids = eligible_ids(entries, scope);
            if !ids.is_empty() {
                return Some((Source::ExactAnchor, 0.90, token.to_owned(), ids));
            }
        }
        let first = token.chars().next()?;
        for (anchor, entries) in anchors {
            if anchor.starts_with(first) && legacy_tok_match(token, anchor) {
                let ids = eligible_ids(entries, scope);
                if !ids.is_empty() {
                    return Some((Source::ApproximateAnchor, 0.82, anchor.clone(), ids));
                }
            }
        }
        None
    }

    /// A small deterministic generator, so the cases are reproducible.
    struct Lcg(u64);

    impl Lcg {
        fn next(&mut self) -> u64 {
            self.0 = self
                .0
                .wrapping_mul(6_364_136_223_846_793_005)
                .wrapping_add(1_442_695_040_888_963_407);
            self.0 >> 33
        }

        fn below(&mut self, n: u64) -> u64 {
            self.next() % n
        }
    }

    // A multibyte scalar makes the byte-length rules matter.
    const ALPHABET: [char; 5] = ['a', 'b', 'c', 'd', 'ö'];
    const SCOPES: [&str; 3] = ["global", "s1", "s2"];

    fn word(rng: &mut Lcg) -> String {
        let len = 3 + rng.below(7) as usize;
        (0..len)
            .map(|_| ALPHABET[rng.below(ALPHABET.len() as u64) as usize])
            .collect()
    }

    #[test]
    fn selection_matches_the_legacy_priorities_on_seeded_inputs() {
        let mut rng = Lcg(0x5EED_A1EC);
        let mut per_priority = [0usize; 3];
        for case in 0..1_500 {
            let mut unique = BTreeMap::new();
            for id in 0..4u32 {
                let scope = SCOPES[rng.below(3) as usize].to_owned();
                unique.insert(
                    word(&mut rng),
                    Entry {
                        id: 100 + id,
                        scope,
                    },
                );
            }
            let mut anchors: BTreeMap<String, Vec<Entry>> = BTreeMap::new();
            for id in 0..24u32 {
                let scope = SCOPES[rng.below(3) as usize].to_owned();
                anchors
                    .entry(word(&mut rng))
                    .or_default()
                    .push(Entry { id, scope });
            }
            let index = AnchorIndex::build(unique.clone(), anchors.clone()).expect("build");
            for _ in 0..12 {
                let token = word(&mut rng);
                let scope = SCOPES[rng.below(3) as usize];
                let expected = legacy_select(&unique, &anchors, &token, scope);
                let actual = index
                    .select(&token, scope)
                    .expect("no unsupported inputs in this domain")
                    .map(|s| (s.source, s.confidence, s.anchor, s.entry_ids));
                assert_eq!(
                    actual, expected,
                    "case {case}: token {token:?} in scope {scope:?}"
                );
                if let Some((source, ..)) = &expected {
                    per_priority[match source {
                        Source::UniqueToken => 0,
                        Source::ExactAnchor => 1,
                        Source::ApproximateAnchor => 2,
                    }] += 1;
                }
            }
        }
        assert!(
            per_priority.iter().all(|&count| count > 0),
            "every priority must be exercised: {per_priority:?}"
        );
    }
}
