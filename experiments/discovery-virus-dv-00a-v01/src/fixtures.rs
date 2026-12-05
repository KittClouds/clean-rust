//! Deterministic fixture populations F01--F12.
//!
//! Every document is generated from a fixed seed with no model, no external
//! data and no pretrained parameters. Ground truth is recorded as original
//! source byte spans *at generation time*, so it is independent of any matcher
//! and cannot be reverse-engineered from candidate output.
//!
//! Authorized mechanisms only: normalization, original offsets, sentence
//! boundaries, multiword spans, overlap, lowercase surfaces, ambiguous aliases,
//! anchor stress. Contextual learning, generational propagation and identity
//! resolution are NOT implemented and their controls are marked OUT_OF_SCOPE.

use std::collections::BTreeMap;

use crate::alex::{EntityKind, Entry};
use crate::json::Json;
use crate::pattern::{build_pattern, Pattern};
use crate::sha256;
use crate::token::Vocab;

pub const FAMILIES: [&str; 12] = [
    "F01_unicode_decoding",
    "F02_source_byte_offsets",
    "F03_normalization_collisions",
    "F04_sentence_boundaries",
    "F05_multiword_spans",
    "F06_overlapping_candidates",
    "F07_lowercase_surfaces",
    "F08_ambiguous_aliases",
    "F09_deterministic_ordering",
    "F10_concentrated_anchor",
    "F11_common_anchor",
    "F12_rare_anchor",
];

#[derive(Clone, Debug)]
pub struct GoldSpan {
    pub start: u32,
    pub end: u32,
    pub label: String,
}

#[derive(Clone, Debug)]
pub struct FixtureDoc {
    pub family: &'static str,
    pub doc_id: String,
    pub text: String,
    pub gold: Vec<GoldSpan>,
}

pub struct FixtureSet {
    pub docs: Vec<FixtureDoc>,
    /// Experimenter-supplied fixture registry (A0 input), not learned.
    pub entries: Vec<Entry>,
    /// Experimenter-supplied fixture pattern inventory (A1 input), not learned.
    pub patterns: Vec<Pattern>,
    /// The exact frozen base vocabulary the pattern ids were resolved against.
    pub vocab: Vocab,
}

#[derive(Clone, Debug)]
struct EntrySpec {
    label: String,
    aliases: Vec<String>,
    kind: EntityKind,
    /// Deliberate duplicate: kept as a second entity at equal authority.
    duplicate: bool,
}

/// Deterministic xorshift64*; only used for filler word choice.
struct Rng(u64);

impl Rng {
    fn new(seed: u64) -> Self {
        Self(seed | 1)
    }

    fn next(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x >> 12;
        x ^= x << 25;
        x ^= x >> 27;
        self.0 = x;
        x.wrapping_mul(0x2545_F491_4F6C_DD1D)
    }

    fn pick<'a, T>(&mut self, items: &'a [T]) -> &'a T {
        &items[(self.next() as usize) % items.len()]
    }

    fn range(&mut self, low: usize, high: usize) -> usize {
        low + (self.next() as usize) % (high - low + 1)
    }
}

const FILLER: &[&str] = &[
    "the", "old", "road", "river", "stone", "silent", "market", "north", "yellow", "window",
    "letter", "quiet", "garden", "morning", "iron", "silver", "bridge", "harbor", "field",
    "candle", "distant", "narrow", "winter", "summer", "paper", "copper", "hollow", "bright",
    "bitter", "smooth", "heavy", "early", "late", "open", "hidden", "broken", "steady", "dull",
];

struct Builder {
    text: String,
    gold: Vec<GoldSpan>,
    entries: Vec<EntrySpec>,
    specs: Vec<String>,
}

impl Builder {
    fn new() -> Self {
        Self {
            text: String::new(),
            gold: Vec::new(),
            entries: Vec::new(),
            specs: Vec::new(),
        }
    }

    fn separate(&mut self) {
        if !self.text.is_empty() && !self.text.ends_with(' ') {
            self.text.push(' ');
        }
    }

    fn word(&mut self, word: &str) {
        self.separate();
        self.text.push_str(word);
    }

    fn end_sentence(&mut self) {
        self.text.push('.');
        self.text.push(' ');
    }

    fn add_entry(&mut self, label: &str, kind: EntityKind, duplicate: bool) {
        let exists = self
            .entries
            .iter()
            .any(|e| e.label == label && e.kind == kind && !e.duplicate);
        if exists {
            if duplicate {
                // A duplicate at equal authority is a distinct entity.
                self.entries.push(EntrySpec {
                    label: label.to_string(),
                    aliases: Vec::new(),
                    kind,
                    duplicate: true,
                });
            }
            return;
        }
        self.entries.push(EntrySpec {
            label: label.to_string(),
            aliases: Vec::new(),
            kind,
            duplicate,
        });
    }

    fn add_alias_entry(&mut self, label: &str, alias: &str, kind: EntityKind) {
        if let Some(entry) = self
            .entries
            .iter_mut()
            .find(|e| e.label == label && e.kind == kind && !e.duplicate)
        {
            if !entry.aliases.iter().any(|a| a == alias) {
                entry.aliases.push(alias.to_string());
            }
            return;
        }
        self.entries.push(EntrySpec {
            label: label.to_string(),
            aliases: vec![alias.to_string()],
            kind,
            duplicate: false,
        });
    }

    fn add_spec(&mut self, spec: &str) {
        if !self.specs.iter().any(|s| s == spec) {
            self.specs.push(spec.to_string());
        }
    }

    /// Plant a surface whose emphasis is the exact byte span. `parts` is joined
    /// by single spaces; the gold span covers exactly those bytes.
    fn plant(&mut self, parts: &[&str], label: &str, kind: EntityKind, spec: &str) -> (u32, u32) {
        self.separate();
        let start = self.text.len() as u32;
        for (i, part) in parts.iter().enumerate() {
            if i > 0 {
                self.text.push(' ');
            }
            self.text.push_str(part);
        }
        let end = self.text.len() as u32;
        self.gold.push(GoldSpan {
            start,
            end,
            label: label.to_string(),
        });
        self.add_entry(label, kind, false);
        self.add_spec(spec);
        (start, end)
    }

    /// Plant a multiword surface as a lowercase-free Concept entry: no
    /// proper-name capitalization gate and no derived short forms.
    fn plant_multi(&mut self, parts: &[&str], spec: &str) -> (u32, u32) {
        let label = parts.join(" ");
        self.plant(parts, &label, EntityKind::Concept, spec)
    }

    /// Plant only text and ground truth; add no entity entry.
    fn plant_text_only(&mut self, parts: &[&str], spec: &str) -> (u32, u32) {
        self.separate();
        let start = self.text.len() as u32;
        for (i, part) in parts.iter().enumerate() {
            if i > 0 {
                self.text.push(' ');
            }
            self.text.push_str(part);
        }
        let end = self.text.len() as u32;
        self.gold.push(GoldSpan {
            start,
            end,
            label: parts.join(" "),
        });
        self.add_spec(spec);
        (start, end)
    }

    fn filler_sentence(&mut self, rng: &mut Rng, words: usize) {
        for _ in 0..words {
            let word = *rng.pick(FILLER);
            self.word(word);
        }
        self.end_sentence();
    }

    fn finish_doc(&mut self, family: &'static str, index: usize) -> FixtureDoc {
        while self.text.ends_with(' ') {
            self.text.pop();
        }
        FixtureDoc {
            family,
            doc_id: format!("{family}-{index:02}"),
            text: std::mem::take(&mut self.text),
            gold: std::mem::take(&mut self.gold),
        }
    }
}

/// Generate the whole fixture population.
pub fn generate(docs_per_family: usize) -> FixtureSet {
    let mut docs = Vec::new();
    let mut entries: Vec<EntrySpec> = Vec::new();
    let mut specs: Vec<String> = Vec::new();

    for (family_index, family) in FAMILIES.iter().enumerate() {
        for index in 0..docs_per_family {
            let mut rng = Rng::new(0xD1_5000 + family_index as u64 * 131 + index as u64);
            let mut b = Builder::new();
            match *family {
                "F01_unicode_decoding" => fixture_unicode(&mut b, &mut rng),
                "F02_source_byte_offsets" => fixture_offsets(&mut b, &mut rng),
                "F03_normalization_collisions" => fixture_normalization(&mut b, &mut rng),
                "F04_sentence_boundaries" => fixture_sentences(&mut b, &mut rng),
                "F05_multiword_spans" => fixture_multiword(&mut b, &mut rng),
                "F06_overlapping_candidates" => fixture_overlap(&mut b, &mut rng),
                "F07_lowercase_surfaces" => fixture_lowercase(&mut b, &mut rng),
                "F08_ambiguous_aliases" => fixture_ambiguous(&mut b, &mut rng),
                "F09_deterministic_ordering" => fixture_ordering(&mut b, &mut rng, index),
                "F10_concentrated_anchor" => fixture_concentrated(&mut b, index),
                "F11_common_anchor" => fixture_common(&mut b, &mut rng),
                "F12_rare_anchor" => fixture_rare(&mut b, &mut rng, index),
                _ => unreachable!(),
            }
            merge_entries(&mut entries, std::mem::take(&mut b.entries));
            for spec in std::mem::take(&mut b.specs) {
                if !specs.iter().any(|s| s == &spec) {
                    specs.push(spec);
                }
            }
            docs.push(b.finish_doc(family, index));
        }
    }

    // Fixture vocabulary: every document token plus every pattern literal.
    let mut vocab = Vocab::from_tokens(Vec::new());
    for doc in &docs {
        let mut scratch = Vocab::from_tokens(Vec::new());
        crate::token::tokenize(&doc.text, &mut scratch);
        for id in 0..scratch.len() as u32 {
            if let Some(text) = scratch.token(id) {
                vocab.intern(text);
            }
        }
    }
    for spec in &specs {
        for raw in spec.split_whitespace() {
            if !raw.starts_with('*') {
                vocab.intern(&crate::normalize::normalize(raw));
            }
        }
    }
    vocab.seal_base();

    let mut patterns = Vec::new();
    for spec in &specs {
        let pattern = build_pattern(
            patterns.len() as u32,
            spec,
            "fixture",
            None,
            &|token| vocab.id(token),
        )
        .expect("fixture pattern must resolve");
        patterns.push(pattern);
    }

    let mut fixture_entries = Vec::new();
    for (index, spec) in entries.into_iter().enumerate() {
        fixture_entries.push(Entry {
            id: index as u64 + 1,
            label: spec.label,
            aliases: spec.aliases,
            kind: spec.kind,
        });
    }

    FixtureSet {
        docs,
        entries: fixture_entries,
        patterns,
        vocab,
    }
}

fn merge_entries(into: &mut Vec<EntrySpec>, items: Vec<EntrySpec>) {
    for item in items {
        if let Some(existing) = into
            .iter_mut()
            .find(|e| e.label == item.label && e.kind == item.kind && !e.duplicate)
        {
            for alias in item.aliases {
                if !existing.aliases.iter().any(|a| a == &alias) {
                    existing.aliases.push(alias);
                }
            }
            if item.duplicate
                && !into
                    .iter()
                    .any(|e| e.label == item.label && e.kind == item.kind && e.duplicate)
            {
                into.push(EntrySpec {
                    label: item.label,
                    aliases: Vec::new(),
                    kind: item.kind,
                    duplicate: true,
                });
            }
        } else {
            into.push(item);
        }
    }
}

fn fixture_unicode(b: &mut Builder, rng: &mut Rng) {
    let n = rng.range(3, 6);
    b.filler_sentence(rng, n);
    b.plant_multi(&["Zo\u{00eb}", "Vale"], "Zo\u{00eb} Vale");
    let n = rng.range(3, 5);
    b.filler_sentence(rng, n);
    // Alex folds ASCII case only: the label and pattern keep the same
    // non-ASCII casing, and the fixture records that limitation explicitly.
    b.plant_multi(&["\u{00c5}nsel", "Kor"], "\u{00c5}nsel Kor");
    let n = rng.range(3, 5);
    b.filler_sentence(rng, n);
    b.plant_multi(&["\u{6771}\u{4eac}", "Gate"], "\u{6771}\u{4eac} Gate");
    let n = rng.range(3, 5);
    b.filler_sentence(rng, n);
}

fn fixture_offsets(b: &mut Builder, rng: &mut Rng) {
    let n = rng.range(3, 5);
    b.filler_sentence(rng, n);
    // An astral emoji before the span shifts byte offsets without adding a
    // token; the gold span and candidate must still agree exactly.
    b.word("\u{1f680}");
    b.plant_multi(&["\u{1d510}ira", "Tass"], "\u{1d510}ira Tass");
    let n = rng.range(3, 5);
    b.filler_sentence(rng, n);
    b.plant_multi(&["\u{00de}orn", "Reach"], "\u{00de}orn Reach");
    let n = rng.range(3, 4);
    b.filler_sentence(rng, n);
}

fn fixture_normalization(b: &mut Builder, rng: &mut Rng) {
    let n = rng.range(3, 4);
    b.filler_sentence(rng, n);
    // Source uses the typographic apostrophe; entry and pattern use ASCII.
    b.plant_multi(&["T\u{2019}ssa", "Kor"], "t'ssa kor");
    let n = rng.range(3, 4);
    b.filler_sentence(rng, n);
    // Em dash in source, ASCII hyphen in the pattern.
    b.plant_multi(&["Mar\u{2014}El", "Point"], "mar-el point");
    let n = rng.range(3, 4);
    b.filler_sentence(rng, n);
}

fn fixture_sentences(b: &mut Builder, rng: &mut Rng) {
    let n = rng.range(3, 4);
    b.filler_sentence(rng, n);
    b.plant_multi(&["Vale", "of", "Hall"], "vale *{1..1} hall");
    let n = rng.range(3, 4);
    b.filler_sentence(rng, n);
    // Negative control: anchor and suffix split across a sentence boundary.
    // No gold span is recorded; a match here is a false positive.
    b.word("Vale");
    b.end_sentence();
    b.word("Hall");
    let n = rng.range(3, 4);
    b.filler_sentence(rng, n);
}

fn fixture_multiword(b: &mut Builder, rng: &mut Rng) {
    let n = rng.range(3, 4);
    b.filler_sentence(rng, n);
    b.plant_multi(
        &["Order", "of", "the", "Silver", "Gate"],
        "order *{1..3} gate",
    );
    let n = rng.range(3, 4);
    b.filler_sentence(rng, n);
    b.plant_multi(
        &["Keepers", "of", "the", "Old", "Vale", "Hall"],
        "keepers *{1..4} hall",
    );
    let n = rng.range(3, 4);
    b.filler_sentence(rng, n);
}

fn fixture_overlap(b: &mut Builder, rng: &mut Rng) {
    let n = rng.range(3, 4);
    b.filler_sentence(rng, n);
    // One source surface, two genuine gold hypotheses that share the token
    // "Oren": "Vale of Oren" and "Oren Tass". A1 must preserve both; A0's
    // leftmost-longest scan necessarily drops the second.
    b.separate();
    let base = b.text.len() as u32;
    b.text.push_str("Vale of Oren Tass");
    let first = "Vale of Oren";
    let second_offset = "Vale of ".len() as u32;
    let tail = "Vale of Oren Tass".len() as u32;
    b.gold.push(GoldSpan {
        start: base,
        end: base + first.len() as u32,
        label: first.to_string(),
    });
    b.gold.push(GoldSpan {
        start: base + second_offset,
        end: base + tail,
        label: "Oren Tass".to_string(),
    });
    b.add_entry("Vale of Oren", EntityKind::Concept, false);
    b.add_entry("Oren Tass", EntityKind::Concept, false);
    b.add_spec("Vale *{1..1} Oren");
    b.add_spec("Oren Tass");
    let n = rng.range(3, 4);
    b.filler_sentence(rng, n);
}

fn fixture_lowercase(b: &mut Builder, rng: &mut Rng) {
    let n = rng.range(2, 4);
    b.filler_sentence(rng, n);
    // Capitalized label in lowercase text: A0's proper-name gate rejects.
    b.plant(&["brin"], "Brin", EntityKind::Character, "brin");
    let n = rng.range(2, 4);
    b.filler_sentence(rng, n);
    // Lowercase label in capitalized text: canonical matching still hits.
    b.plant(&["Sable"], "sable", EntityKind::Character, "sable");
    let n = rng.range(2, 4);
    b.filler_sentence(rng, n);
    // Lowercase multiword concept: no gate, exact span.
    b.plant_multi(&["house", "of", "vale"], "house *{1..1} vale");
    let n = rng.range(2, 4);
    b.filler_sentence(rng, n);
}

fn fixture_ambiguous(b: &mut Builder, rng: &mut Rng) {
    let n = rng.range(3, 4);
    b.filler_sentence(rng, n);
    // Two entities share the surface "Mercer" at equal authority.
    b.plant(&["Mercer"], "Mercer", EntityKind::Character, "mercer");
    b.add_entry("Mercer", EntityKind::Character, true);
    let n = rng.range(3, 4);
    b.filler_sentence(rng, n);
    // Explicit alias on a differently-labelled entity.
    b.add_alias_entry("Ryan", "Quicksave", EntityKind::Character);
    b.plant_text_only(&["Quicksave"], "quicksave");
    let n = rng.range(3, 4);
    b.filler_sentence(rng, n);
}

fn fixture_ordering(b: &mut Builder, rng: &mut Rng, index: usize) {
    for _ in 0..8 {
        let n = rng.range(2, 3);
    b.filler_sentence(rng, n);
        let suffix = if index % 2 == 0 { "Hall" } else { "Gate" };
        b.plant_multi(
            &["Vale", "of", suffix],
            &format!("Vale *{{1..1}} {suffix}"),
        );
    }
    let n = rng.range(2, 3);
    b.filler_sentence(rng, n);
}

fn fixture_concentrated(b: &mut Builder, index: usize) {
    // Every pattern shares the anchor "vex"; suffixes are the two most common
    // words in the population, so "vex" stays the rarest literal.
    let suffixes = ["the", "of"];
    let suffix = suffixes[index % suffixes.len()];
    for variant in 0..2 {
        let middle = FILLER[(index + variant) % FILLER.len()];
        b.plant_multi(&["vex", middle, suffix], &format!("vex *{{1..1}} {suffix}"));
        b.end_sentence();
    }
}

fn fixture_common(b: &mut Builder, rng: &mut Rng) {
    let n = rng.range(2, 3);
    b.filler_sentence(rng, n);
    // Structural stress spans anchored on very common words. These are not
    // entity claims; they measure common-anchor over-triggering.
    b.plant_multi(&["the", "old", "of"], "the *{1..1} of");
    b.end_sentence();
    let n = rng.range(2, 3);
    b.filler_sentence(rng, n);
    b.plant_multi(&["of", "stone", "and"], "of *{1..1} and");
    b.end_sentence();
    let n = rng.range(2, 3);
    b.filler_sentence(rng, n);
}

fn fixture_rare(b: &mut Builder, rng: &mut Rng, index: usize) {
    let names = ["zephyr", "quill", "onyx", "ember", "cobalt", "morrow", "sallow", "tallow"];
    let n = rng.range(2, 3);
    b.filler_sentence(rng, n);
    let name = names[index % names.len()];
    b.plant_multi(&[name, "Reach"], &format!("{name} Reach"));
    let n = rng.range(2, 3);
    b.filler_sentence(rng, n);
    b.plant_multi(&[name, "Watch"], &format!("{name} Watch"));
    let n = rng.range(2, 3);
    b.filler_sentence(rng, n);
}

/// Exact-span scoring. Predicted spans are compared as a multiset against gold.
#[derive(Clone, Copy, Debug, Default)]
pub struct Score {
    pub gold: u64,
    pub predicted: u64,
    pub true_positive: u64,
    pub false_positive: u64,
    pub false_negative: u64,
}

impl Score {
    pub fn precision(&self) -> f64 {
        if self.predicted == 0 {
            0.0
        } else {
            self.true_positive as f64 / self.predicted as f64
        }
    }

    pub fn recall(&self) -> f64 {
        if self.gold == 0 {
            0.0
        } else {
            self.true_positive as f64 / self.gold as f64
        }
    }

    pub fn f1(&self) -> f64 {
        let (p, r) = (self.precision(), self.recall());
        if p + r == 0.0 {
            0.0
        } else {
            2.0 * p * r / (p + r)
        }
    }
}

pub fn score_spans(gold: &[GoldSpan], predicted: &[(u32, u32)]) -> Score {
    let mut gold_counts: BTreeMap<(u32, u32), u64> = BTreeMap::new();
    for span in gold {
        *gold_counts.entry((span.start, span.end)).or_insert(0) += 1;
    }
    let mut predicted_counts: BTreeMap<(u32, u32), u64> = BTreeMap::new();
    for &span in predicted {
        *predicted_counts.entry(span).or_insert(0) += 1;
    }
    let mut tp = 0u64;
    for (span, count) in &predicted_counts {
        let available = gold_counts.get(span).copied().unwrap_or(0);
        tp += (*count).min(available);
    }
    let predicted_total = predicted.len() as u64;
    let gold_total = gold.len() as u64;
    Score {
        gold: gold_total,
        predicted: predicted_total,
        true_positive: tp,
        false_positive: predicted_total - tp,
        false_negative: gold_total - tp,
    }
}

pub fn manifest(set: &FixtureSet) -> Json {
    let mut family_json = Vec::new();
    for family in FAMILIES {
        let family_docs = set.docs.iter().filter(|d| d.family == family);
        let docs = family_docs.clone().count();
        let gold = family_docs.map(|d| d.gold.len()).sum::<usize>();
        family_json.push(
            Json::obj()
                .put("family", family)
                .put("documents", docs as u64)
                .put("gold_spans", gold as u64),
        );
    }
    let mut canonical = String::new();
    for doc in &set.docs {
        canonical.push_str(&doc.doc_id);
        canonical.push('\t');
        canonical.push_str(&sha256::hex(&sha256::digest(doc.text.as_bytes())));
        canonical.push('\n');
    }
    Json::obj()
        .put("fixture_documents", set.docs.len() as u64)
        .put(
            "fixture_gold_spans",
            set.docs.iter().map(|d| d.gold.len()).sum::<usize>() as u64,
        )
        .put("fixture_entries", set.entries.len() as u64)
        .put("fixture_patterns", set.patterns.len() as u64)
        .put("families", Json::Arr(family_json))
        .put(
            "corpus_sha256",
            sha256::hex(&sha256::digest(canonical.as_bytes())),
        )
}
