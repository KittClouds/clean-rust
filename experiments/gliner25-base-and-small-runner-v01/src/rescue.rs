use std::collections::{BTreeMap, HashSet};
use std::path::Path;

use aho_corasick::{AhoCorasick, AhoCorasickBuilder, MatchKind};
use anyhow::{Context, Result};
use serde::{Deserialize, Serialize};

use crate::fast_engine::ExtractedMention;

#[derive(Debug, Deserialize)]
struct RegistryFile {
    entities: Vec<RegistryEntity>,
}

#[derive(Debug, Deserialize)]
struct RegistryEntity {
    label: String,
    kind: String,
    #[serde(default)]
    custom_kind: Option<String>,
    #[serde(default)]
    ner_mention_count: usize,
}

#[derive(Debug, Clone)]
struct SurfaceEntry {
    story_label: String,
}

/// Exact Pharos/Alex-style deterministic lexical matcher over the Shortrun entity registry.
/// Used for Arm D (Deterministic Rescue) and Arm E (Pharos-Guided Selective Routing).
pub struct DeterministicRegistryMatcher {
    ac: AhoCorasick,
    entries: Vec<SurfaceEntry>,
    known_tokens_lower: HashSet<String>,
    stopwords_lower: HashSet<&'static str>,
}

#[derive(Debug, Clone, Serialize)]
pub struct WindowScreening {
    pub registry_hits: usize,
    pub novel_cap_candidates: usize,
    pub invoke_neural: bool,
}

impl DeterministicRegistryMatcher {
    /// Loads the R05 entity registry and admits capitalized proper-noun entity surfaces
    /// (filtering out lowercase common-noun noise like "hoodie", "dumpster", "pile", "crates"
    /// that Phoenix R05's generic ENTITY lane logged).
    pub fn from_registry_file(path: &Path, min_mention_count: usize) -> Result<Self> {
        let raw = std::fs::read_to_string(path)
            .with_context(|| format!("read registry {}", path.display()))?;
        let reg: RegistryFile = serde_json::from_str(&raw)?;

        // Deduplicate by exact surface label, keeping highest mention count and mapping kind
        // cleanly into the 11-label story-v1 schema.
        let mut best: BTreeMap<String, (usize, String)> = BTreeMap::new();
        for e in reg.entities {
            let label = e.label.trim().to_owned();
            if label.len() < 2 {
                continue;
            }
            // Admit only capitalized proper-noun surfaces (matching R05 Alex capitalized filter)
            // and skip conjunction spans ("Ryan and Lanka", "Jamie and Ki-jung") & all-caps interjections ("BLEEP").
            let first_ch = label.chars().next().unwrap_or('a');
            if !first_ch.is_uppercase() {
                continue;
            }
            if label.contains(" and ") || label == "BLEEP" || label.starts_with("Welcome to ") {
                continue;
            }
            if e.ner_mention_count < min_mention_count {
                continue;
            }
            let story_label = map_registry_kind(&e.kind, e.custom_kind.as_deref()).to_owned();
            best.entry(label)
                .and_modify(|cur| {
                    if e.ner_mention_count > cur.0 {
                        *cur = (e.ner_mention_count, story_label.clone());
                    }
                })
                .or_insert((e.ner_mention_count, story_label));
        }

        let mut patterns = Vec::with_capacity(best.len());
        let mut entries = Vec::with_capacity(best.len());
        let mut known_tokens_lower = HashSet::new();
        for (label, (_cnt, story_label)) in best {
            for tok in label.split(|c: char| !c.is_alphanumeric() && c != '-') {
                if !tok.is_empty() {
                    known_tokens_lower.insert(tok.to_lowercase());
                }
            }
            patterns.push(label);
            entries.push(SurfaceEntry { story_label });
        }

        let ac = AhoCorasickBuilder::new()
            .match_kind(MatchKind::LeftmostLongest)
            .build(&patterns)?;

        let stopwords_lower: HashSet<&'static str> = [
            "the",
            "a",
            "an",
            "and",
            "or",
            "but",
            "if",
            "then",
            "else",
            "when",
            "while",
            "where",
            "what",
            "who",
            "whom",
            "whose",
            "which",
            "why",
            "how",
            "this",
            "that",
            "these",
            "those",
            "there",
            "here",
            "they",
            "them",
            "their",
            "theirs",
            "we",
            "us",
            "our",
            "ours",
            "you",
            "your",
            "yours",
            "he",
            "him",
            "his",
            "she",
            "her",
            "hers",
            "it",
            "its",
            "i",
            "i'm",
            "i've",
            "i'll",
            "i'd",
            "my",
            "mine",
            "me",
            "not",
            "no",
            "yes",
            "yeah",
            "well",
            "oh",
            "ah",
            "uh",
            "hey",
            "ok",
            "okay",
            "sure",
            "just",
            "only",
            "even",
            "still",
            "now",
            "soon",
            "again",
            "already",
            "always",
            "never",
            "maybe",
            "perhaps",
            "really",
            "actually",
            "probably",
            "finally",
            "suddenly",
            "after",
            "before",
            "during",
            "until",
            "since",
            "from",
            "into",
            "onto",
            "over",
            "under",
            "between",
            "through",
            "across",
            "behind",
            "beside",
            "around",
            "about",
            "against",
            "without",
            "within",
            "with",
            "for",
            "of",
            "to",
            "in",
            "on",
            "at",
            "by",
            "as",
            "is",
            "are",
            "was",
            "were",
            "be",
            "been",
            "being",
            "have",
            "has",
            "had",
            "do",
            "does",
            "did",
            "can",
            "could",
            "will",
            "would",
            "shall",
            "should",
            "may",
            "might",
            "must",
            "one",
            "two",
            "three",
            "four",
            "five",
            "six",
            "seven",
            "eight",
            "nine",
            "ten",
            "first",
            "second",
            "third",
            "last",
            "next",
            "some",
            "any",
            "all",
            "every",
            "each",
            "both",
            "few",
            "many",
            "much",
            "more",
            "most",
            "other",
            "another",
            "such",
            "chapter",
            "part",
            "prologue",
            "epilogue",
            "look",
            "wait",
            "stop",
            "come",
            "go",
            "get",
            "let",
            "let's",
            "don't",
            "can't",
            "won't",
            "didn't",
            "wasn't",
            "aren't",
            "isn't",
            "couldn't",
            "wouldn't",
            "shouldn't",
            "haven't",
            "hasn't",
            "hadn't",
            "that's",
            "there's",
            "here's",
            "he's",
            "she's",
            "it's",
            "we're",
            "they're",
            "you're",
            "what's",
            "who's",
            "good",
            "bad",
            "great",
            "little",
            "big",
            "old",
            "new",
            "right",
            "left",
            "back",
            "down",
            "up",
            "out",
            "off",
            "away",
            "please",
            "thank",
            "thanks",
            "sorry",
            "excuse",
            "damn",
            "hell",
            "god",
            "jesus",
            "fuck",
            "shit",
            "no",
            "nothing",
            "something",
            "everything",
            "anything",
            "someone",
            "everyone",
            "anyone",
            "nobody",
            "somebody",
            "everybody",
            "anybody",
            "time",
            "day",
            "night",
            "morning",
            "evening",
            "today",
            "tomorrow",
            "yesterday",
            "man",
            "woman",
            "boy",
            "girl",
            "guy",
            "kid",
            "people",
            "men",
            "women",
            "sir",
            "ma'am",
            "boss",
        ]
        .into_iter()
        .collect();

        Ok(Self {
            ac,
            entries,
            known_tokens_lower,
            stopwords_lower,
        })
    }

    pub fn surface_count(&self) -> usize {
        self.entries.len()
    }

    /// Scans `text` for exact whole-word matches of registered capitalized entity surfaces.
    pub fn scan_exact(&self, text: &str) -> Vec<ExtractedMention> {
        let bytes = text.as_bytes();
        let mut out = Vec::new();
        for m in self.ac.find_iter(text) {
            let s = m.start();
            let e = m.end();
            // Whole-word ASCII/UTF-8 boundary guard
            let left_ok = s == 0 || !is_word_char(text[..s].chars().next_back().unwrap_or(' '));
            let right_ok =
                e == bytes.len() || !is_word_char(text[e..].chars().next().unwrap_or(' '));
            if !left_ok || !right_ok {
                continue;
            }
            let entry = &self.entries[m.pattern().as_usize()];
            out.push(ExtractedMention {
                text: text[s..e].to_owned(),
                label: entry.story_label.clone(),
                score: 1.0,
                byte_start: s,
                byte_end: e,
                word_start: 0,
                word_end: 0,
                provenance: "deterministic_registry".to_owned(),
            });
        }
        out
    }

    /// Arm D: merges neural mentions with exact deterministic registry hits, adding any
    /// registry hit that does not overlap an existing neural mention.
    pub fn rescue_mentions(
        &self,
        text: &str,
        neural: Vec<ExtractedMention>,
    ) -> (Vec<ExtractedMention>, usize) {
        let reg_hits = self.scan_exact(text);
        let mut merged = neural;
        let mut rescued = 0usize;
        for hit in reg_hits {
            let overlaps = merged
                .iter()
                .any(|m| m.byte_start < hit.byte_end && hit.byte_start < m.byte_end);
            if !overlaps {
                merged.push(hit);
                rescued += 1;
            }
        }
        merged.sort_by_key(|m| (m.byte_start, m.byte_end));
        (merged, rescued)
    }

    /// Arm E: fast Pharos-style deterministic screen over a window to decide whether
    /// novel unanchored capitalized candidates exist that warrant neural NER invocation.
    pub fn screen_window(&self, text: &str, min_novel_to_route: usize) -> WindowScreening {
        let reg_hits = self.scan_exact(text);
        let mut novel_cap_candidates = 0usize;

        // Track sentence-initial position so ordinary sentence starters are not treated
        // as novel entity candidates unless they appear mid-sentence or are multi-word titles.
        let mut at_sentence_start = true;
        let mut idx = 0usize;
        let bytes = text.as_bytes();
        while idx < bytes.len() {
            let ch = text[idx..].chars().next().unwrap();
            let ch_len = ch.len_utf8();
            if matches!(ch, '.' | '!' | '?' | '\n' | '\r') {
                at_sentence_start = true;
                idx += ch_len;
                continue;
            }
            if ch.is_whitespace()
                || matches!(
                    ch,
                    '"' | '\'' | '“' | '”' | '‘' | '’' | '(' | '[' | '—' | '-'
                )
            {
                idx += ch_len;
                continue;
            }
            if ch.is_alphabetic() {
                let tok_start = idx;
                while idx < bytes.len() {
                    let c = text[idx..].chars().next().unwrap();
                    if c.is_alphanumeric() || c == '-' || c == '\'' || c == '’' {
                        idx += c.len_utf8();
                    } else {
                        break;
                    }
                }
                let tok_end = idx;
                let tok = &text[tok_start..tok_end];
                let covered_by_reg = reg_hits
                    .iter()
                    .any(|h| h.byte_start <= tok_start && tok_end <= h.byte_end);
                if !covered_by_reg && ch.is_uppercase() && tok.len() >= 2 {
                    let low = tok
                        .trim_end_matches("'s")
                        .trim_end_matches("’s")
                        .to_lowercase();
                    let is_known_part = self.known_tokens_lower.contains(&low);
                    let is_stop = self.stopwords_lower.contains(low.as_str());
                    if !is_known_part && !is_stop && !at_sentence_start {
                        novel_cap_candidates += 1;
                    }
                }
                at_sentence_start = false;
                continue;
            }
            idx += ch_len;
        }

        WindowScreening {
            registry_hits: reg_hits.len(),
            novel_cap_candidates,
            invoke_neural: novel_cap_candidates >= min_novel_to_route,
        }
    }
}

fn is_word_char(c: char) -> bool {
    c.is_alphanumeric() || c == '_'
}

fn map_registry_kind(kind: &str, custom_kind: Option<&str>) -> &'static str {
    match kind {
        "character" | "npc" => "person",
        "location" => "location",
        "faction" => "organization",
        "event" => "event",
        "concept" => "concept",
        _ => match custom_kind {
            Some("ENTITY") => "item",
            _ => "concept",
        },
    }
}
