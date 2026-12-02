//! Frozen Iteration 2 deterministic alternate-query generator, safety validator,
//! and protected-ID document-coverage admission guard (`prot_tokens_in_doc`)
//! built around unmodified `phoenix-lexical-qps` V2.01.

use std::collections::{HashMap, HashSet};
use std::fs::File;
use std::io::BufReader;
use std::path::Path;

use anyhow::Result;
use neon_lexical_substrate::{
    Expansion, QpsIndex, QueryGroup, SearchHit, SearchScratch, MAXIMUM_QUERY_GROUPS,
};
use serde::{Deserialize, Serialize};

pub const TOP_K: usize = 100;
pub const LITERAL_WEIGHT: f32 = 1.0;

/// Frozen Iteration 2 operating point (DEV q50 threshold constant; never tuned on VALIDATION/HELD_OUT).
pub const FROZEN_TRIGGER_L0_TOP1_LT: f32 = 30.522;
pub const FROZEN_K_LOCK: usize = 8;
pub const FROZEN_SCALE: f32 = 0.50;

const INFLECTION_SUFFIXES: [&str; 6] = ["ies", "ied", "ing", "ed", "es", "s"];

const STOPWORDS: &[&str] = &[
    "a", "an", "and", "are", "as", "at", "be", "been", "being", "but", "by", "can", "could", "did",
    "do", "does", "doing", "done", "for", "from", "had", "has", "have", "having", "he", "her",
    "here", "hers", "him", "his", "how", "i", "if", "in", "into", "is", "it", "its", "may", "me",
    "might", "more", "most", "must", "my", "no", "not", "of", "on", "or", "other", "our", "out",
    "over", "same", "shall", "she", "should", "so", "some", "such", "than", "that", "the", "their",
    "them", "then", "there", "these", "they", "this", "those", "through", "to", "too", "under",
    "up", "very", "was", "we", "were", "what", "when", "where", "which", "while", "who", "whom",
    "why", "will", "with", "would", "you", "your",
];

/// Audited biomedical disease aliases used solely as a lexical retrieval equivalence,
/// never as an established factual identity assertion.
pub const NAMED_DISEASE_TOKENS: &[&str] = &[
    "covid",
    "19",
    "sars",
    "cov2",
    "cov",
    "2",
    "coronavirus",
    "2019",
    "ncov",
];

const EXPLICIT_NEGATIONS: &[&str] = &["not", "never", "without", "no", "neither", "nor"];

const POLARITY_ROLE_PAIRS: &[(&str, &str)] = &[
    ("allow", "forbid"),
    ("forbid", "allow"),
    ("allows", "forbids"),
    ("forbids", "allows"),
    ("prove", "disprove"),
    ("disprove", "prove"),
    ("proved", "disproved"),
    ("disproved", "proved"),
    ("holds", "lacks"),
    ("lacks", "holds"),
    ("hold", "lack"),
    ("lack", "hold"),
    ("current", "former"),
    ("former", "current"),
    ("active", "deprecated"),
    ("deprecated", "active"),
    ("active", "inactive"),
    ("inactive", "active"),
    ("increase", "decrease"),
    ("decrease", "increase"),
    ("increases", "decreases"),
    ("decreases", "increases"),
    ("rise", "fall"),
    ("fall", "rise"),
    ("accept", "reject"),
    ("reject", "accept"),
    ("approve", "block"),
    ("block", "approve"),
    ("approved", "blocked"),
    ("blocked", "approved"),
    ("true", "false"),
    ("false", "true"),
    ("start", "stop"),
    ("stop", "start"),
    ("begin", "end"),
    ("end", "begin"),
    ("old", "new"),
    ("new", "old"),
    ("always", "never"),
    ("never", "always"),
    ("supported", "unresolved"),
    ("unresolved", "supported"),
    ("replaced", "preserved"),
    ("preserved", "replaced"),
    ("must", "may"),
    ("may", "must"),
    ("transfer", "receive"),
    ("receive", "transfer"),
    ("transferred", "received"),
    ("received", "transferred"),
    ("supersede", "precede"),
    ("precede", "supersede"),
    ("superseded", "preceded"),
    ("preceded", "superseded"),
    ("depends", "supports"),
    ("supports", "depends"),
    ("depend", "support"),
    ("support", "depend"),
    ("latest", "initial"),
    ("initial", "latest"),
];

const SCAFFOLDING_PREFIXES: &[&str] = &[
    "what are the best ways to ",
    "what is the best way to ",
    "what is the difference between ",
    "what are some ways to ",
    "what are some good ",
    "how do i ",
    "how can i ",
    "how can you ",
    "how do you ",
    "how would you ",
    "how does ",
    "how do ",
    "what is the ",
    "what are the ",
    "what was the ",
    "which of the ",
    "can you ",
    "could you ",
    "why do ",
    "why does ",
    "why is ",
    "why are ",
    "find runs that ",
    "show notes about ",
    "where is ",
];

const TITLE_SCAFFOLD_PHRASES: &[&str] = &[
    "an experience report",
    "a case study",
    "a comprehensive review",
    "a literature review",
    "a systematic review",
    "a brief review",
    "a review of",
    "a review",
    "a survey of",
    "a study of",
];

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum GuardMode {
    /// Pre-guard baseline: no document-level protected-token admission filtering.
    None,
    /// Primary frozen guard: every non-disease protected token must appear verbatim in doc;
    /// if the query uses audited named disease tokens under A3_Bio, at least one audited
    /// named disease token must appear in doc.
    BioConsistent,
    /// Strict diagnostic guard: every protected token from the original query (including
    /// numeric/acronym components like `19` or `covid`) must appear verbatim in doc.
    Strict,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct ProtToken {
    pub token: String,
    pub orig: String,
    pub protected: bool,
}

#[derive(Clone, Debug, Default, Serialize)]
pub struct GuardTelemetry {
    pub queries_triggered_with_prot: usize,
    pub alt_candidates_checked: usize,
    pub alt_candidates_rejected: usize,
    pub queries_with_guard_rejection: usize,
}

#[derive(Debug, Deserialize)]
struct LexiconFileJson {
    datasets: HashMap<String, DatasetLexiconJson>,
    global_idf: HashMap<String, f64>,
}

#[derive(Debug, Deserialize)]
struct DatasetLexiconJson {
    n_docs: usize,
    df: HashMap<String, u64>,
    idf: HashMap<String, f64>,
}

#[derive(Clone, Debug)]
pub struct DatasetLexicon {
    pub n_docs: usize,
    pub df: HashMap<String, u64>,
    pub idf: HashMap<String, f64>,
    pub stems: HashMap<String, Vec<(String, u64)>>,
}

#[derive(Clone, Debug)]
pub struct CorpusLexicon {
    pub datasets: HashMap<String, DatasetLexicon>,
    pub global_idf: HashMap<String, f64>,
}

#[derive(Clone, Copy)]
enum PatSeg {
    Lit(&'static str),
    HyphOrSpace,
    OptHyphOrSpace,
    OptS,
}

struct PhraseRule {
    segs: &'static [PatSeg],
    reps: &'static [&'static str],
    is_bio: bool,
}

const PHRASE_RULES: &[PhraseRule] = &[
    // PHRASE_RULES_STRICT (43 rules matching build_lexicon_and_alternates.py exactly)
    PhraseRule {
        segs: &[
            PatSeg::Lit("after"),
            PatSeg::HyphOrSpace,
            PatSeg::Lit("tax"),
        ],
        reps: &["net"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[
            PatSeg::Lit("e"),
            PatSeg::HyphOrSpace,
            PatSeg::Lit("commerce"),
        ],
        reps: &["e trade", "ecommerce"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("e"), PatSeg::HyphOrSpace, PatSeg::Lit("trade")],
        reps: &["e commerce"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("no one")],
        reps: &["none"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("rolled back")],
        reps: &["reverted"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("out of memory")],
        reps: &["oom"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("shut down")],
        reps: &["terminated"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("gave up")],
        reps: &["aborted"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("spin up")],
        reps: &["launch"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("tear down")],
        reps: &["destroy"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("fall back")],
        reps: &["revert"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("check in")],
        reps: &["commit"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("difference between")],
        reps: &["vs comparison"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("pros and cons")],
        reps: &["advantages disadvantages"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("lose weight")],
        reps: &["weight loss"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("side effect"), PatSeg::OptS],
        reps: &["adverse effects"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("remote sensing")],
        reps: &["remotely sensed"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("remotely sensed")],
        reps: &["remote sensing"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("sentiment analysis")],
        reps: &["opinion mining"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("machine learning")],
        reps: &["ml"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("natural language processing")],
        reps: &["nlp"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("artificial intelligence")],
        reps: &["ai"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("deep learning")],
        reps: &["neural network"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("software defect"), PatSeg::OptS],
        reps: &["software bugs"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("predicting defect"), PatSeg::OptS],
        reps: &["defect prediction bug"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[
            PatSeg::Lit("cross"),
            PatSeg::HyphOrSpace,
            PatSeg::Lit("protection"),
        ],
        reps: &["cross immunity"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("social distancing")],
        reps: &["physical distancing"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("face mask"), PatSeg::OptS],
        reps: &["respirator"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[
            PatSeg::Lit("self"),
            PatSeg::HyphOrSpace,
            PatSeg::Lit("driving"),
        ],
        reps: &["autonomous vehicle"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("global warming")],
        reps: &["climate change"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("climate change")],
        reps: &["global warming"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("solar power")],
        reps: &["photovoltaic energy"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("capital punishment")],
        reps: &["death penalty"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("death penalty")],
        reps: &["capital punishment"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("gun control")],
        reps: &["firearm regulation"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[
            PatSeg::Lit("same"),
            PatSeg::HyphOrSpace,
            PatSeg::Lit("sex marriage"),
        ],
        reps: &["gay marriage"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("gay marriage")],
        reps: &["same sex marriage"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("health care")],
        reps: &["healthcare"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("healthcare")],
        reps: &["health care"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("vegetarianism")],
        reps: &["vegetarian diet"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("going veggie")],
        reps: &["vegetarian"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("mortality rate")],
        reps: &["death rate"],
        is_bio: false,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("cell phone")],
        reps: &["mobile phone smartphone"],
        is_bio: false,
    },
    // PHRASE_RULES_BIO_ALIASES (4 audited biomedical aliases; lexical retrieval only)
    PhraseRule {
        segs: &[
            PatSeg::Lit("covid"),
            PatSeg::OptHyphOrSpace,
            PatSeg::Lit("19"),
        ],
        reps: &["sars cov 2 coronavirus", "coronavirus"],
        is_bio: true,
    },
    PhraseRule {
        segs: &[
            PatSeg::Lit("sars"),
            PatSeg::OptHyphOrSpace,
            PatSeg::Lit("cov"),
            PatSeg::OptHyphOrSpace,
            PatSeg::Lit("2"),
        ],
        reps: &["covid 19 coronavirus", "coronavirus"],
        is_bio: true,
    },
    PhraseRule {
        segs: &[
            PatSeg::Lit("sars"),
            PatSeg::OptHyphOrSpace,
            PatSeg::Lit("cov2"),
        ],
        reps: &["covid 19 coronavirus", "coronavirus"],
        is_bio: true,
    },
    PhraseRule {
        segs: &[PatSeg::Lit("coronavirus")],
        reps: &["covid 19 sars cov 2", "sars cov 2"],
        is_bio: true,
    },
];

#[inline]
pub fn is_stopword(w: &str) -> bool {
    STOPWORDS.contains(&w)
}

#[inline]
pub fn is_named_disease_token(w: &str) -> bool {
    NAMED_DISEASE_TOKENS.contains(&w)
}

#[inline]
pub fn has_digit_or_underscore(tok: &str) -> bool {
    tok.chars().any(|c| c.is_ascii_digit() || c == '_')
}

#[inline]
fn is_re_word(c: char) -> bool {
    c.is_alphanumeric() || c == '_'
}

/// Exact QPS lowercase tokenization matching `phoenix-lexical-qps/src/tokenize.rs`.
pub fn qps_tokenize_plain(text: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut buf = String::new();
    for ch in text.chars() {
        if ch.is_alphanumeric() || ch == '_' {
            buf.extend(ch.to_lowercase());
        } else if !buf.is_empty() {
            out.push(std::mem::take(&mut buf));
        }
    }
    if !buf.is_empty() {
        out.push(buf);
    }
    out
}

/// Tokenize into lowercase QPS tokens while tagging protected IDs, versions, codes, and numbers.
pub fn qps_tokenize_with_protection(text: &str) -> Vec<ProtToken> {
    let mut tokens = Vec::new();
    let mut rest = text;
    while !rest.is_empty() {
        let (_, first_ch) = rest.char_indices().next().unwrap();
        if first_ch.is_alphanumeric() || matches!(first_ch, '_' | '-' | '.') {
            let mut end = rest.len();
            for (idx, ch) in rest.char_indices() {
                if !(ch.is_alphanumeric() || matches!(ch, '_' | '-' | '.')) {
                    end = idx;
                    break;
                }
            }
            let raw_span = &rest[..end];
            rest = &rest[end..];
            let span = raw_span.trim_matches(|c| c == '-' || c == '.');
            if span.is_empty() {
                continue;
            }
            let span_has_marker = span.chars().any(|c| c.is_ascii_digit() || c == '_');
            let mut srest = span;
            while !srest.is_empty() {
                let c0 = srest.chars().next().unwrap();
                if c0.is_alphanumeric() || c0 == '_' {
                    let mut send = srest.len();
                    for (idx, ch) in srest.char_indices() {
                        if !(ch.is_alphanumeric() || ch == '_') {
                            send = idx;
                            break;
                        }
                    }
                    let orig = &srest[..send];
                    srest = &srest[send..];
                    let lower: String = orig.chars().flat_map(|c| c.to_lowercase()).collect();
                    let has_digit_or_us = has_digit_or_underscore(&lower);
                    let mut saw_ascii_alpha = false;
                    let mut all_ascii_upper = true;
                    for c in orig.chars() {
                        if c.is_ascii_alphabetic() {
                            saw_ascii_alpha = true;
                            if !c.is_ascii_uppercase() {
                                all_ascii_upper = false;
                            }
                        }
                    }
                    let is_upper_prefix = span_has_marker && saw_ascii_alpha && all_ascii_upper;
                    tokens.push(ProtToken {
                        token: lower,
                        orig: orig.to_string(),
                        protected: has_digit_or_us || is_upper_prefix,
                    });
                } else {
                    srest = &srest[c0.len_utf8()..];
                }
            }
        } else {
            rest = &rest[first_ch.len_utf8()..];
        }
    }
    tokens
}

/// Tokenize literal query groups capped at `MAXIMUM_QUERY_GROUPS = 128` for `QpsIndex::search_groups_into`.
pub fn tokenize_literal_tokens(text: &str) -> Vec<String> {
    let mut tokens: Vec<String> = qps_tokenize_with_protection(text)
        .into_iter()
        .map(|t| t.token)
        .collect();
    if tokens.len() > MAXIMUM_QUERY_GROUPS {
        tokens.truncate(MAXIMUM_QUERY_GROUPS);
    }
    tokens
}

/// Validate an alternate query against Phoenix safety invariants (`phoenix_safety.py`).
pub fn validate_alternate_query(
    orig_text: &str,
    alt_text: &str,
    allow_named_disease_aliases: bool,
) -> (bool, String, String) {
    let mut orig_tok_objs = qps_tokenize_with_protection(orig_text);
    orig_tok_objs.truncate(MAXIMUM_QUERY_GROUPS);
    let orig_tokens: Vec<String> = orig_tok_objs.iter().map(|t| t.token.clone()).collect();

    let mut alt_tokens = qps_tokenize_plain(alt_text);
    if alt_tokens.is_empty() {
        return (false, "empty_alt".to_string(), String::new());
    }
    if alt_tokens.len() > MAXIMUM_QUERY_GROUPS {
        alt_tokens.truncate(MAXIMUM_QUERY_GROUPS);
    }
    if alt_tokens == orig_tokens {
        return (false, "identical_to_orig".to_string(), String::new());
    }

    let orig_set: HashSet<&str> = orig_tokens.iter().map(|s| s.as_str()).collect();
    let alt_set: HashSet<&str> = alt_tokens.iter().map(|s| s.as_str()).collect();
    let orig_has_disease = orig_tokens.iter().any(|t| is_named_disease_token(t));

    // Rule 1: Protected-ID / numeric / version integrity
    for obj in &orig_tok_objs {
        if obj.protected && !alt_set.contains(obj.token.as_str()) {
            if allow_named_disease_aliases && is_named_disease_token(&obj.token) && orig_has_disease
            {
                continue;
            }
            return (
                false,
                format!("dropped_protected_id:{}", obj.token),
                String::new(),
            );
        }
    }
    for at in &alt_tokens {
        if has_digit_or_underscore(at) && !orig_set.contains(at.as_str()) {
            if allow_named_disease_aliases && is_named_disease_token(at) && orig_has_disease {
                continue;
            }
            return (
                false,
                format!("introduced_id_or_number:{at}"),
                String::new(),
            );
        }
    }

    // Rule 2: Polarity, modality, negation, and role-reversal integrity
    for &(a, b) in POLARITY_ROLE_PAIRS {
        if orig_set.contains(a) && alt_set.contains(b) && !orig_set.contains(b) {
            return (false, format!("polarity_role_flip:{a}->{b}"), String::new());
        }
    }
    for &neg in EXPLICIT_NEGATIONS {
        if alt_set.contains(neg) && !orig_set.contains(neg) {
            return (false, format!("introduced_negation:{neg}"), String::new());
        }
    }
    if orig_tokens.len() <= 25 {
        for &neg in &["not", "never", "without", "no"] {
            if orig_set.contains(neg) && !alt_set.contains(neg) {
                return (
                    false,
                    format!("dropped_short_query_negation:{neg}"),
                    String::new(),
                );
            }
        }
    }

    (true, "ok".to_string(), alt_tokens.join(" "))
}

/// Strictly inflectional stemmer matching `conservative_stem` in `build_lexicon_and_alternates.py`.
pub fn conservative_stem(word: &str) -> String {
    let char_len = word.chars().count();
    if char_len < 4 || !word.chars().all(char::is_alphabetic) {
        return word.to_string();
    }
    for suf in INFLECTION_SUFFIXES {
        if let Some(base) = word.strip_suffix(suf) {
            if base.chars().count() >= 3 {
                return base.to_string();
            }
        }
    }
    if char_len >= 5 && word.ends_with('y') {
        let before_y = word[..word.len() - 1].chars().next_back().unwrap_or('a');
        if !matches!(before_y, 'a' | 'e' | 'i' | 'o' | 'u') {
            return word[..word.len() - 1].to_string();
        }
    }
    word.to_string()
}

pub fn build_inflection_buckets(
    df_map: &HashMap<String, u64>,
) -> HashMap<String, Vec<(String, u64)>> {
    let mut stems: HashMap<String, Vec<(String, u64)>> = HashMap::new();
    for (w, &c) in df_map {
        if c >= 5 && w.chars().count() >= 4 && w.chars().all(char::is_alphabetic) && !is_stopword(w)
        {
            let st = conservative_stem(w);
            if st.chars().count() >= 3 {
                stems.entry(st).or_default().push((w.clone(), c));
            }
        }
    }
    stems.retain(|_, items| items.len() >= 2);
    for items in stems.values_mut() {
        items.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
        items.truncate(6);
    }
    stems
}

impl CorpusLexicon {
    /// Load `cache/corpus_lexicon.json` and rebuild exact inflectional stem buckets deterministically.
    pub fn from_json_path(path: &Path) -> Result<Self> {
        let f = File::open(path)?;
        let raw: LexiconFileJson = serde_json::from_reader(BufReader::new(f))?;
        let mut datasets = HashMap::with_capacity(raw.datasets.len());
        for (name, ds) in raw.datasets {
            let stems = build_inflection_buckets(&ds.df);
            datasets.insert(
                name,
                DatasetLexicon {
                    n_docs: ds.n_docs,
                    df: ds.df,
                    idf: ds.idf,
                    stems,
                },
            );
        }
        Ok(Self {
            datasets,
            global_idf: raw.global_idf,
        })
    }

    /// Union lexicon matching `build_union_adv_lexicon` for standalone 36-case adversarial evaluation.
    pub fn build_union_adv_lexicon(&self) -> DatasetLexicon {
        let mut df_sum: HashMap<String, u64> = HashMap::new();
        let mut stems_sum: HashMap<String, HashMap<String, u64>> = HashMap::new();
        let mut total_docs = 0usize;
        for ds in self.datasets.values() {
            total_docs += ds.n_docs;
            for (w, &c) in &ds.df {
                *df_sum.entry(w.clone()).or_insert(0) += c;
            }
            for (st, items) in &ds.stems {
                let entry = stems_sum.entry(st.clone()).or_default();
                for (w, c) in items {
                    *entry.entry(w.clone()).or_insert(0) += *c;
                }
            }
        }
        let stems = stems_sum
            .into_iter()
            .map(|(st, mp)| {
                let mut vec: Vec<(String, u64)> = mp.into_iter().collect();
                vec.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
                (st, vec)
            })
            .collect();
        DatasetLexicon {
            n_docs: total_docs,
            df: df_sum,
            idf: self.global_idf.clone(),
            stems,
        }
    }
}

fn first_n_chars_eq(a: &str, b: &str, n: usize) -> bool {
    let mut ia = a.chars();
    let mut ib = b.chars();
    for _ in 0..n {
        match (ia.next(), ib.next()) {
            (Some(ca), Some(cb)) if ca == cb => {}
            _ => return false,
        }
    }
    true
}

fn find_morph_siblings(word: &str, ds_lex: &DatasetLexicon) -> Vec<String> {
    let char_len = word.chars().count();
    if char_len < 4 || !word.chars().all(char::is_alphabetic) || is_stopword(word) {
        return Vec::new();
    }
    let st = conservative_stem(word);
    let Some(items) = ds_lex.stems.get(&st) else {
        return Vec::new();
    };
    let df_self = ds_lex.df.get(word).copied().unwrap_or(0);
    let min_df = 10u64.max((0.2 * df_self as f64) as u64);
    items
        .iter()
        .filter(|(w, c)| {
            let wlen = w.chars().count();
            w != word
                && wlen >= 4
                && first_n_chars_eq(w, word, 4)
                && (wlen <= char_len || *c >= min_df)
        })
        .map(|(w, _)| w.clone())
        .collect()
}

/// Detect hyphenated compounds `([a-zA-Z]{2,})-([a-zA-Z]{2,})` in lowercase text matching Python regex `\b`.
fn find_attested_hyphen_merges(
    orig_lower: &str,
    df_map: &HashMap<String, u64>,
) -> HashMap<(String, String), String> {
    let mut merges = HashMap::new();
    let bytes = orig_lower.as_bytes();
    let mut i = 0usize;
    while i < bytes.len() {
        if bytes[i].is_ascii_alphabetic() {
            let start_a = i;
            let prev_is_word = orig_lower[..start_a]
                .chars()
                .next_back()
                .map(is_re_word)
                .unwrap_or(false);
            while i < bytes.len() && bytes[i].is_ascii_alphabetic() {
                i += 1;
            }
            let end_a = i;
            if !prev_is_word && end_a - start_a >= 2 && i < bytes.len() && bytes[i] == b'-' {
                let start_b = i + 1;
                let mut j = start_b;
                while j < bytes.len() && bytes[j].is_ascii_alphabetic() {
                    j += 1;
                }
                if j - start_b >= 2 {
                    let next_is_word = orig_lower[j..]
                        .chars()
                        .next()
                        .map(is_re_word)
                        .unwrap_or(false);
                    if !next_is_word {
                        let a = &orig_lower[start_a..end_a];
                        let b = &orig_lower[start_b..j];
                        let joined = format!("{a}{b}");
                        if df_map.contains_key(&joined) {
                            merges.insert((a.to_string(), b.to_string()), joined);
                        }
                    }
                }
            }
        } else {
            let ch = orig_lower[i..].chars().next().unwrap();
            i += ch.len_utf8();
        }
    }
    merges
}

pub fn gen_a1_morph_decompound(orig_text: &str, ds_lex: &DatasetLexicon) -> Vec<String> {
    let mut tok_objs = qps_tokenize_with_protection(orig_text);
    tok_objs.truncate(MAXIMUM_QUERY_GROUPS);
    if tok_objs.is_empty() {
        return Vec::new();
    }
    let toks: Vec<&str> = tok_objs.iter().map(|t| t.token.as_str()).collect();
    let df_map = &ds_lex.df;
    let idf_map = &ds_lex.idf;

    let orig_lower = orig_text.to_lowercase();
    let hyphen_merges = find_attested_hyphen_merges(&orig_lower, df_map);

    // Split long compound tokens >= 8 chars into 2 attested tokens (df >= 10)
    let mut split_map: HashMap<String, (String, String)> = HashMap::new();
    for &t in &toks {
        let chars: Vec<char> = t.chars().collect();
        if chars.len() >= 8 && chars.iter().all(|c| c.is_alphabetic()) && !split_map.contains_key(t)
        {
            let mut best_split: Option<(String, String)> = None;
            let mut best_score = 0u64;
            for k in 3..(chars.len() - 2) {
                let left: String = chars[..k].iter().collect();
                let right: String = chars[k..].iter().collect();
                if !is_stopword(&left) && !is_stopword(&right) {
                    let dl = df_map.get(&left).copied().unwrap_or(0);
                    let dr = df_map.get(&right).copied().unwrap_or(0);
                    if dl >= 10 && dr >= 10 {
                        let sc = dl.min(dr);
                        if sc > best_score {
                            best_score = sc;
                            best_split = Some((left, right));
                        }
                    }
                }
            }
            if let Some(bs) = best_split {
                if df_map.get(t).copied().unwrap_or(0) < 200 {
                    split_map.insert(t.to_string(), bs);
                }
            }
        }
    }

    // Alt 1
    let mut alt1: Vec<String> = Vec::new();
    let mut changed1 = false;
    let mut i = 0usize;
    while i < toks.len() {
        if i + 1 < toks.len() {
            if let Some(joined) = hyphen_merges.get(&(toks[i].to_string(), toks[i + 1].to_string()))
            {
                alt1.push(joined.clone());
                changed1 = true;
                i += 2;
                continue;
            }
        }
        let t = toks[i];
        if !tok_objs[i].protected {
            let sibs = find_morph_siblings(t, ds_lex);
            if !sibs.is_empty() && sibs[0] != t {
                alt1.push(sibs[0].clone());
                changed1 = true;
            } else if let Some((l, r)) = split_map.get(t) {
                alt1.push(l.clone());
                alt1.push(r.clone());
                changed1 = true;
            } else {
                alt1.push(t.to_string());
            }
        } else {
            alt1.push(t.to_string());
        }
        i += 1;
    }

    // Alt 2
    let mut alt2: Vec<String> = Vec::new();
    let mut changed2 = false;
    for (idx, &t) in toks.iter().enumerate() {
        if tok_objs[idx].protected {
            alt2.push(t.to_string());
            continue;
        }
        let sibs = find_morph_siblings(t, ds_lex);
        if sibs.len() >= 2 {
            let pick = sibs[1..]
                .iter()
                .min_by_key(|w| {
                    (
                        w.chars().count(),
                        std::cmp::Reverse(df_map.get(*w).copied().unwrap_or(0)),
                    )
                })
                .unwrap();
            alt2.push(pick.clone());
            changed2 = true;
        } else if !sibs.is_empty() && !changed1 {
            alt2.push(sibs[0].clone());
            changed2 = true;
        } else if let Some((l, r)) = split_map.get(t) {
            if alt1.first().map(|s| s.as_str()) != Some(l.as_str()) {
                alt2.push(l.clone());
                alt2.push(r.clone());
                changed2 = true;
            } else {
                alt2.push(t.to_string());
            }
        } else {
            alt2.push(t.to_string());
        }
    }

    let mut out = Vec::new();
    for (mut cand_toks, ch) in [(alt1, changed1), (alt2, changed2)] {
        if !ch {
            continue;
        }
        if toks.len() > 25 {
            let mut seen: HashSet<String> = HashSet::new();
            let mut uniq: Vec<String> = Vec::new();
            for w in cand_toks {
                if has_digit_or_underscore(&w) || (!is_stopword(&w) && w.chars().count() > 1) {
                    if seen.insert(w.clone()) {
                        uniq.push(w);
                    }
                }
            }
            let mut ranked = uniq.clone();
            ranked.sort_by(|a, b| {
                let sa = if has_digit_or_underscore(a) {
                    100.0
                } else {
                    idf_map.get(a).copied().unwrap_or(1.0)
                };
                let sb = if has_digit_or_underscore(b) {
                    100.0
                } else {
                    idf_map.get(b).copied().unwrap_or(1.0)
                };
                sb.total_cmp(&sa)
            });
            ranked.truncate(14);
            let top_w: HashSet<String> = ranked.into_iter().collect();
            cand_toks = uniq.into_iter().filter(|w| top_w.contains(w)).collect();
        }
        cand_toks.truncate(MAXIMUM_QUERY_GROUPS);
        let txt = cand_toks.join(" ");
        let (ok, _, norm) = validate_alternate_query(orig_text, &txt, false);
        if ok && !out.contains(&norm) {
            out.push(norm);
        }
    }
    out.truncate(2);
    out
}

pub fn strip_scaffolding(lower_text: &str) -> String {
    let mut s = lower_text.trim().to_string();
    for &p in SCAFFOLDING_PREFIXES {
        if let Some(rest) = s.strip_prefix(p) {
            s = rest.to_string();
            break;
        }
    }
    for &tp in TITLE_SCAFFOLD_PHRASES {
        if s.contains(tp) {
            s = s.replace(tp, " ");
        }
    }
    s
}

pub fn gen_a2_salient_distill(orig_text: &str, ds_lex: &DatasetLexicon) -> Vec<String> {
    let full_tok_objs = qps_tokenize_with_protection(orig_text);
    let full_len = full_tok_objs.len();
    let mut tok_objs = full_tok_objs;
    tok_objs.truncate(MAXIMUM_QUERY_GROUPS);
    if tok_objs.is_empty() {
        return Vec::new();
    }
    let toks: Vec<String> = tok_objs.iter().map(|t| t.token.clone()).collect();
    let idf_map = &ds_lex.idf;

    let stripped_toks = if full_len <= MAXIMUM_QUERY_GROUPS {
        qps_tokenize_plain(&strip_scaffolding(&orig_text.to_lowercase()))
    } else {
        toks.clone()
    };

    let mut tf: HashMap<&str, u64> = HashMap::new();
    for t in &stripped_toks {
        if !is_stopword(t) && t.chars().count() > 1 {
            *tf.entry(t.as_str()).or_insert(0) += 1;
        }
    }
    let use_orig_tf = tf.is_empty();
    let mut tf_owned: HashMap<String, u64> = if use_orig_tf {
        let mut m = HashMap::new();
        for t in &toks {
            if !is_stopword(t) && t.chars().count() > 1 {
                *m.entry(t.clone()).or_insert(0) += 1;
            }
        }
        m
    } else {
        tf.into_iter().map(|(k, v)| (k.to_string(), v)).collect()
    };
    if tf_owned.is_empty() {
        return Vec::new();
    }

    let mut prot_ordered: Vec<String> = Vec::new();
    let mut prot_set: HashSet<String> = HashSet::new();
    for obj in &tok_objs {
        if obj.protected && prot_set.insert(obj.token.clone()) {
            prot_ordered.push(obj.token.clone());
        }
    }

    let n_orig = toks.len();
    let k_keep = if n_orig > 25 {
        10
    } else if n_orig >= 9 {
        6
    } else {
        tf_owned.len()
    };

    let mut uniq_ordered: Vec<String> = Vec::new();
    let mut seen: HashSet<String> = HashSet::new();
    for w in &stripped_toks {
        if tf_owned.contains_key(w) && seen.insert(w.clone()) {
            uniq_ordered.push(w.clone());
        }
    }
    for pt in &prot_ordered {
        if seen.insert(pt.clone()) {
            uniq_ordered.push(pt.clone());
        }
    }

    let mut ranked_idx: Vec<(usize, f64)> = uniq_ordered
        .iter()
        .enumerate()
        .map(|(idx, w)| {
            let sc = if prot_set.contains(w) {
                1000.0
            } else {
                (*tf_owned.entry(w.clone()).or_insert(0) as f64)
                    * idf_map.get(w).copied().unwrap_or(4.0)
            };
            (idx, sc)
        })
        .collect();
    ranked_idx.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));

    let ranked: Vec<String> = ranked_idx
        .iter()
        .map(|(idx, _)| uniq_ordered[*idx].clone())
        .collect();
    let mut keep_set: HashSet<&str> = ranked.iter().take(k_keep).map(|s| s.as_str()).collect();
    for pt in &prot_set {
        keep_set.insert(pt.as_str());
    }
    let alt1_toks: Vec<String> = uniq_ordered
        .iter()
        .filter(|w| keep_set.contains(w.as_str()))
        .cloned()
        .collect();
    let alt1_txt = alt1_toks.join(" ");

    let alt2_txt = if n_orig > 25 {
        let first_sent = orig_text
            .split(&['.', '!', '?', '\n'][..])
            .next()
            .unwrap_or("");
        let fs_toks: Vec<String> = qps_tokenize_plain(first_sent)
            .into_iter()
            .filter(|w| !is_stopword(w) && w.chars().count() > 1)
            .collect();
        let fs_seen: HashSet<String> = fs_toks.iter().cloned().collect();
        let extra: Vec<String> = ranked
            .iter()
            .filter(|w| !fs_seen.contains(*w))
            .take(6)
            .cloned()
            .collect();
        let mut alt2_toks: Vec<String> = fs_toks.into_iter().take(12).collect();
        alt2_toks.extend(extra);
        for pt in &prot_ordered {
            if !alt2_toks.contains(pt) {
                alt2_toks.push(pt.clone());
            }
        }
        alt2_toks.truncate(MAXIMUM_QUERY_GROUPS);
        alt2_toks.join(" ")
    } else {
        let mut alt2_toks: Vec<String> = Vec::with_capacity(alt1_toks.len());
        let mut changed_morph = false;
        for w in &alt1_toks {
            if prot_set.contains(w) {
                alt2_toks.push(w.clone());
            } else {
                let sibs = find_morph_siblings(w, ds_lex);
                if !sibs.is_empty() && sibs[0] != *w {
                    alt2_toks.push(sibs[0].clone());
                    changed_morph = true;
                } else {
                    alt2_toks.push(w.clone());
                }
            }
        }
        if !changed_morph && alt1_toks.len() >= 5 {
            let mut top4: HashSet<&str> = ranked.iter().take(4).map(|s| s.as_str()).collect();
            for pt in &prot_set {
                top4.insert(pt.as_str());
            }
            alt2_toks = alt1_toks
                .iter()
                .filter(|w| top4.contains(w.as_str()))
                .cloned()
                .collect();
        }
        alt2_toks.join(" ")
    };

    let mut out = Vec::new();
    for cand in [alt1_txt, alt2_txt] {
        if !cand.is_empty() {
            let (ok, _, norm) = validate_alternate_query(orig_text, &cand, false);
            if ok && !out.contains(&norm) {
                out.push(norm);
            }
        }
    }
    out.truncate(2);
    out
}

fn match_segs_recursive(s: &str, pos: usize, segs: &[PatSeg]) -> Option<usize> {
    if segs.is_empty() {
        let right_ok = s[pos..]
            .chars()
            .next()
            .map(|c| !is_re_word(c))
            .unwrap_or(true);
        return if right_ok { Some(pos) } else { None };
    }
    match segs[0] {
        PatSeg::Lit(lit) => {
            if s[pos..].starts_with(lit) {
                match_segs_recursive(s, pos + lit.len(), &segs[1..])
            } else {
                None
            }
        }
        PatSeg::HyphOrSpace => {
            let b = s.as_bytes().get(pos).copied();
            if matches!(b, Some(b'-' | b' ')) {
                match_segs_recursive(s, pos + 1, &segs[1..])
            } else {
                None
            }
        }
        PatSeg::OptHyphOrSpace => {
            let b = s.as_bytes().get(pos).copied();
            if matches!(b, Some(b'-' | b' ')) {
                if let Some(end) = match_segs_recursive(s, pos + 1, &segs[1..]) {
                    return Some(end);
                }
            }
            match_segs_recursive(s, pos, &segs[1..])
        }
        PatSeg::OptS => {
            if s.as_bytes().get(pos).copied() == Some(b's') {
                if let Some(end) = match_segs_recursive(s, pos + 1, &segs[1..]) {
                    return Some(end);
                }
            }
            match_segs_recursive(s, pos, &segs[1..])
        }
    }
}

fn replace_rule_with_placeholder(txt: &str, segs: &[PatSeg], ph: &str) -> Option<String> {
    let mut out = String::new();
    let mut last = 0usize;
    let mut pos = 0usize;
    let mut matched_any = false;
    while pos < txt.len() {
        let left_ok = txt[..pos]
            .chars()
            .next_back()
            .map(|c| !is_re_word(c))
            .unwrap_or(true);
        if left_ok {
            if let Some(end) = match_segs_recursive(txt, pos, segs) {
                if !matched_any {
                    out.reserve(txt.len() + ph.len());
                    matched_any = true;
                }
                out.push_str(&txt[last..pos]);
                out.push_str(ph);
                last = end;
                pos = end.max(pos + 1);
                continue;
            }
        }
        let ch = txt[pos..].chars().next().unwrap();
        pos += ch.len_utf8();
    }
    if matched_any {
        out.push_str(&txt[last..]);
        Some(out)
    } else {
        None
    }
}

pub fn distill_with_phrase_rewrites(
    orig_text: &str,
    ds_lex: &DatasetLexicon,
    allow_named_disease_aliases: bool,
) -> Vec<String> {
    let mut tok_objs = qps_tokenize_with_protection(orig_text);
    tok_objs.truncate(MAXIMUM_QUERY_GROUPS);
    if tok_objs.is_empty() {
        return Vec::new();
    }

    let prefix_text = if tok_objs.len() < MAXIMUM_QUERY_GROUPS {
        orig_text.to_string()
    } else {
        orig_text
            .split_whitespace()
            .take(140)
            .collect::<Vec<_>>()
            .join(" ")
    };
    let lower = prefix_text.to_lowercase();

    let prot_toks: Vec<String> = tok_objs
        .iter()
        .filter(|t| t.protected)
        .map(|t| t.token.clone())
        .collect();
    let orig_set: HashSet<&str> = tok_objs.iter().map(|t| t.token.as_str()).collect();
    let idf_map = &ds_lex.idf;

    let mut rewritten_variants: Vec<String> = Vec::new();
    for opt_idx in 0..2 {
        let mut txt = lower.clone();
        let mut placeholders: Vec<(String, &'static str)> = Vec::new();
        for (r_idx, rule) in PHRASE_RULES.iter().enumerate() {
            if rule.is_bio && !allow_named_disease_aliases {
                continue;
            }
            let ph = format!(" __phr_{r_idx}__ ");
            if let Some(replaced) = replace_rule_with_placeholder(&txt, rule.segs, &ph) {
                txt = replaced;
                let rep = rule.reps[opt_idx.min(rule.reps.len() - 1)];
                placeholders.push((ph.trim().to_string(), rep));
            }
        }
        if placeholders.is_empty() {
            continue;
        }
        for (ph_key, rep) in placeholders {
            txt = txt.replace(&ph_key, &format!(" {rep} "));
        }
        let cleaned = strip_scaffolding(&txt);
        let ctoks = qps_tokenize_plain(&cleaned);
        let mut kept: Vec<String> = ctoks
            .into_iter()
            .filter(|w| {
                !is_stopword(w) && (w.chars().count() > 1 || w.chars().all(|c| c.is_ascii_digit()))
            })
            .collect();
        for pt in &prot_toks {
            let skip_disease = allow_named_disease_aliases
                && matches!(
                    pt.as_str(),
                    "covid" | "19" | "sars" | "cov2" | "cov" | "2" | "coronavirus"
                );
            if !skip_disease && !kept.contains(pt) {
                kept.push(pt.clone());
            }
        }
        if kept.len() > 14 {
            let mut seen: HashSet<String> = HashSet::new();
            let mut uniq: Vec<String> = Vec::new();
            for w in kept {
                if seen.insert(w.clone()) {
                    uniq.push(w);
                }
            }
            let mut ranked = uniq.clone();
            ranked.sort_by(|a, b| {
                let sa = if !orig_set.contains(a.as_str()) {
                    50.0
                } else {
                    idf_map.get(a).copied().unwrap_or(4.0)
                };
                let sb = if !orig_set.contains(b.as_str()) {
                    50.0
                } else {
                    idf_map.get(b).copied().unwrap_or(4.0)
                };
                sb.total_cmp(&sa)
            });
            ranked.truncate(14);
            let top_w: HashSet<String> = ranked.into_iter().collect();
            kept = uniq.into_iter().filter(|w| top_w.contains(w)).collect();
        }
        kept.truncate(MAXIMUM_QUERY_GROUPS);
        let cand = kept.join(" ");
        let (ok, _, norm) = validate_alternate_query(orig_text, &cand, allow_named_disease_aliases);
        if ok && !rewritten_variants.contains(&norm) {
            rewritten_variants.push(norm);
        }
    }
    rewritten_variants.truncate(2);
    rewritten_variants
}

/// Deterministic `A123_Combined_CPU` generator matching `build_lexicon_and_alternates.py` composition:
/// `dedup(a3_bio[:1] + a2_salient[:2] + a1_morph[:1])[:2]`.
pub fn gen_a123_combined(orig_text: &str, ds_lex: &DatasetLexicon) -> Vec<String> {
    let mut comb: Vec<String> = Vec::with_capacity(2);
    let a3b = distill_with_phrase_rewrites(orig_text, ds_lex, true);
    if let Some(first_a3) = a3b.into_iter().next() {
        comb.push(first_a3);
    }
    let a2 = gen_a2_salient_distill(orig_text, ds_lex);
    for cand in a2.into_iter().take(2) {
        if !comb.contains(&cand) {
            comb.push(cand);
        }
        if comb.len() >= 2 {
            return comb;
        }
    }
    let a1 = gen_a1_morph_decompound(orig_text, ds_lex);
    if let Some(first_a1) = a1.into_iter().next() {
        if !comb.contains(&first_a1) {
            comb.push(first_a1);
        }
    }
    comb.truncate(2);
    comb
}

/// Extract unique lowercase protected tokens in first-appearance order from the leading 128 tokens
/// of the original query, plus whether any token belongs to `NAMED_DISEASE_TOKENS`.
pub fn extract_orig_protected_tokens(orig_text: &str) -> (Vec<String>, bool) {
    let mut tok_objs = qps_tokenize_with_protection(orig_text);
    tok_objs.truncate(MAXIMUM_QUERY_GROUPS);
    let mut prot: Vec<String> = Vec::new();
    let mut seen: HashSet<String> = HashSet::new();
    let mut orig_has_disease = false;
    for t in tok_objs {
        if is_named_disease_token(&t.token) {
            orig_has_disease = true;
        }
        if t.protected && seen.insert(t.token.clone()) {
            prot.push(t.token);
        }
    }
    (prot, orig_has_disease)
}

#[inline]
fn token_eq_lower(raw_tok: &str, target_lower: &str) -> bool {
    if raw_tok.is_ascii() {
        raw_tok.eq_ignore_ascii_case(target_lower)
    } else {
        raw_tok
            .chars()
            .flat_map(|c| c.to_lowercase())
            .eq(target_lower.chars())
    }
}

#[inline]
fn token_is_named_disease_ci(raw_tok: &str) -> bool {
    if raw_tok.is_ascii() {
        NAMED_DISEASE_TOKENS
            .iter()
            .any(|&dt| raw_tok.eq_ignore_ascii_case(dt))
    } else {
        false
    }
}

/// Zero-heap-allocation streaming check verifying whether `title` + `body` covers all required
/// original-query protected tokens before admitting a candidate alternate hit.
pub fn doc_covers_protected(
    title: &str,
    body: &str,
    orig_prot: &[String],
    orig_has_disease: bool,
    mode: GuardMode,
) -> bool {
    if mode == GuardMode::None || orig_prot.is_empty() {
        return true;
    }

    // Track up to 64 protected tokens inline on the stack (more than enough; fallback to Vec).
    let mut stack_seen = [false; 64];
    let mut heap_seen = Vec::new();
    let seen: &mut [bool] = if orig_prot.len() <= 64 {
        &mut stack_seen[..orig_prot.len()]
    } else {
        heap_seen.resize(orig_prot.len(), false);
        &mut heap_seen
    };

    let mut need_indices = [0usize; 64];
    let mut need_vec = Vec::new();
    let mut required_count = 0usize;
    let mut has_disease_in_prot = false;

    for (idx, pt) in orig_prot.iter().enumerate() {
        if mode == GuardMode::BioConsistent && orig_has_disease && is_named_disease_token(pt) {
            has_disease_in_prot = true;
        } else {
            if orig_prot.len() <= 64 {
                need_indices[required_count] = idx;
            } else {
                need_vec.push(idx);
            }
            required_count += 1;
        }
    }
    let need_disease_group =
        mode == GuardMode::BioConsistent && orig_has_disease && has_disease_in_prot;

    let mut matched_required = 0usize;
    let mut saw_disease_in_doc = !need_disease_group;

    if matched_required == required_count && saw_disease_in_doc {
        return true;
    }

    for field in [title, body] {
        let mut bytes_rest = field;
        while !bytes_rest.is_empty() {
            // Find start of token (`is_alphanumeric() || '_'`)
            let mut start_off = None;
            for (idx, ch) in bytes_rest.char_indices() {
                if ch.is_alphanumeric() || ch == '_' {
                    start_off = Some(idx);
                    break;
                }
            }
            let Some(s_idx) = start_off else { break };
            let after_start = &bytes_rest[s_idx..];
            let mut end_off = after_start.len();
            for (idx, ch) in after_start.char_indices() {
                if !(ch.is_alphanumeric() || ch == '_') {
                    end_off = idx;
                    break;
                }
            }
            let raw_tok = &after_start[..end_off];
            bytes_rest = &after_start[end_off..];

            if !saw_disease_in_doc && token_is_named_disease_ci(raw_tok) {
                saw_disease_in_doc = true;
                if matched_required == required_count {
                    return true;
                }
            }
            let indices_slice: &[usize] = if orig_prot.len() <= 64 {
                &need_indices[..required_count]
            } else {
                &need_vec
            };
            for &pi in indices_slice {
                if !seen[pi] && token_eq_lower(raw_tok, &orig_prot[pi]) {
                    seen[pi] = true;
                    matched_required += 1;
                    if matched_required == required_count && saw_disease_in_doc {
                        return true;
                    }
                }
            }
        }
    }

    matched_required == required_count && saw_disease_in_doc
}

/// Rank-locked `M1_LockTopP` merge with integrated `prot_tokens_in_doc` guard before admitting
/// any alternate-route candidate outside `L0[..k_lock]`.
pub fn merge_m1_lock_top_p_with_docs<'a, F>(
    l0: &[(u64, f32)],
    alt: &[(u64, f32)],
    k_lock: usize,
    scale: f32,
    orig_prot: &[String],
    orig_has_disease: bool,
    guard_mode: GuardMode,
    mut doc_text_fn: F,
    telemetry: &mut GuardTelemetry,
) -> Vec<u64>
where
    F: FnMut(u64) -> (&'a str, &'a str),
{
    let mut out: Vec<u64> = Vec::with_capacity(TOP_K);
    let mut locked: HashSet<u64> = HashSet::with_capacity(k_lock);
    for &(d, _) in l0.iter().take(k_lock) {
        if locked.insert(d) {
            out.push(d);
        }
    }

    let mut cands: HashMap<u64, (f32, bool)> = HashMap::new();
    for &(d, s) in l0.iter().skip(k_lock) {
        if !locked.contains(&d) {
            cands.insert(d, (s, true));
        }
    }

    let check_prot = guard_mode != GuardMode::None && !orig_prot.is_empty();
    if check_prot && !alt.is_empty() {
        telemetry.queries_triggered_with_prot += 1;
    }
    let mut rejected_this_q = 0usize;

    for &(d, s) in alt {
        if locked.contains(&d) {
            continue;
        }
        if check_prot {
            telemetry.alt_candidates_checked += 1;
            let (title, body) = doc_text_fn(d);
            if !doc_covers_protected(title, body, orig_prot, orig_has_disease, guard_mode) {
                telemetry.alt_candidates_rejected += 1;
                rejected_this_q += 1;
                continue;
            }
        }
        let sc = s * scale;
        cands
            .entry(d)
            .and_modify(|(cur, _)| {
                if sc > *cur {
                    *cur = sc;
                }
            })
            .or_insert((sc, false));
    }

    if rejected_this_q > 0 {
        telemetry.queries_with_guard_rejection += 1;
    }

    let mut rem: Vec<(u64, f32, bool)> = cands
        .into_iter()
        .map(|(d, (s, in_l0))| (d, s, in_l0))
        .collect();
    rem.sort_by(|a, b| {
        b.1.total_cmp(&a.1)
            .then_with(|| b.2.cmp(&a.2))
            .then_with(|| a.0.cmp(&b.0))
    });
    for (d, _, _) in rem {
        if out.len() >= TOP_K {
            break;
        }
        out.push(d);
    }
    out
}

pub fn run_literal_query(
    index: &QpsIndex,
    tokens: &[String],
    scratch: &mut SearchScratch,
    hits: &mut Vec<SearchHit>,
) -> Result<Vec<(u64, f32)>> {
    if tokens.is_empty() {
        return Ok(Vec::new());
    }
    let single_exps: Vec<[Expansion<'_>; 1]> = tokens
        .iter()
        .map(|t| {
            [Expansion {
                term: t.as_str(),
                quality: LITERAL_WEIGHT,
            }]
        })
        .collect();
    let groups: Vec<QueryGroup<'_>> = single_exps
        .iter()
        .map(|exps| QueryGroup { expansions: exps })
        .collect();
    hits.clear();
    index.search_groups_into(&groups, TOP_K, scratch, hits)?;
    Ok(hits.iter().map(|h| (h.external_id, h.score)).collect())
}

pub fn run_alternates_for_query(
    index: &QpsIndex,
    alt_texts: &[String],
    scratch: &mut SearchScratch,
    hits: &mut Vec<SearchHit>,
) -> Result<(Vec<(u64, f32)>, usize)> {
    let mut best: HashMap<u64, f32> = HashMap::new();
    let mut n_run = 0usize;
    for alt in alt_texts.iter().take(2) {
        let toks = tokenize_literal_tokens(alt);
        if toks.is_empty() {
            continue;
        }
        n_run += 1;
        let res = run_literal_query(index, &toks, scratch, hits)?;
        for (doc, sc) in res {
            best.entry(doc)
                .and_modify(|e| {
                    if sc > *e {
                        *e = sc;
                    }
                })
                .or_insert(sc);
        }
    }
    let mut merged: Vec<(u64, f32)> = best.into_iter().collect();
    merged.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    if merged.len() > TOP_K {
        merged.truncate(TOP_K);
    }
    Ok((merged, n_run))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_lexicon() -> DatasetLexicon {
        let mut df = HashMap::new();
        df.insert("worker".to_string(), 120);
        df.insert("workers".to_string(), 80);
        df.insert("failed".to_string(), 90);
        df.insert("fail".to_string(), 70);
        df.insert("memory".to_string(), 150);
        df.insert("reverted".to_string(), 40);
        df.insert("deployment".to_string(), 110);
        df.insert("coronavirus".to_string(), 300);
        df.insert("covid".to_string(), 500);
        let stems = build_inflection_buckets(&df);
        let idf = df
            .keys()
            .map(|k| (k.clone(), 3.0))
            .collect::<HashMap<_, _>>();
        DatasetLexicon {
            n_docs: 1000,
            df,
            idf,
            stems,
        }
    }

    #[test]
    fn protected_id_and_polarity_validators_match_python_contract() {
        let toks =
            qps_tokenize_with_protection("Diagnose error code ERR_404 and PR-1842 in V2.01.");
        let prot: Vec<&str> = toks
            .iter()
            .filter(|t| t.protected)
            .map(|t| t.token.as_str())
            .collect();
        assert_eq!(prot, vec!["err_404", "pr", "1842", "v2", "01"]);

        assert!(
            !validate_alternate_query(
                "Load checkpoint FF-LFM3-09 weights.",
                "load checkpoint ff_lfm3_08 weights",
                false
            )
            .0
        );
        assert!(
            !validate_alternate_query(
                "Which module depends on qps?",
                "which module supports on qps",
                false
            )
            .0
        );
        assert!(
            validate_alternate_query(
                "Which workers failed out of memory?",
                "workers failed oom",
                false
            )
            .0
        );
    }

    #[test]
    fn single_pass_phrase_rewrite_does_not_chain_covid_to_coronavirus_and_back() {
        let lex = sample_lexicon();
        let alts = distill_with_phrase_rewrites("what is the origin of COVID-19", &lex, true);
        assert_eq!(alts.len(), 2);
        assert_eq!(alts[0], "origin sars cov 2 coronavirus");
        assert_eq!(alts[1], "origin coronavirus");
    }

    #[test]
    fn doc_coverage_guard_blocks_wrong_id_shortening_bypasses() {
        let (prot_404, d_404) =
            extract_orig_protected_tokens("Diagnose error code ERR_404 in router.");
        assert!(!d_404);
        assert!(!doc_covers_protected(
            "",
            "Error ERR_500 indicates internal panic.",
            &prot_404,
            d_404,
            GuardMode::BioConsistent
        ));
        assert!(doc_covers_protected(
            "",
            "Router returned ERR_404 on gateway.",
            &prot_404,
            d_404,
            GuardMode::BioConsistent
        ));

        let (prot_ub, d_ub) = extract_orig_protected_tokens("Verify head parameters for UB-44.");
        assert!(!doc_covers_protected(
            "",
            "LFM3 uses 452,985 trainable parameters.",
            &prot_ub,
            d_ub,
            GuardMode::BioConsistent
        ));
        assert!(doc_covers_protected(
            "",
            "Head parameters for UB-44 confirmed.",
            &prot_ub,
            d_ub,
            GuardMode::BioConsistent
        ));

        let (prot_cov, d_cov) = extract_orig_protected_tokens("what is the origin of COVID-19");
        assert!(d_cov);
        assert!(doc_covers_protected(
            "Origin of SARS-CoV-2",
            "Genetic analysis of coronavirus.",
            &prot_cov,
            d_cov,
            GuardMode::BioConsistent
        ));
        assert!(!doc_covers_protected(
            "Origin of SARS-CoV-2",
            "Genetic analysis of coronavirus.",
            &prot_cov,
            d_cov,
            GuardMode::Strict
        ));
        assert!(!doc_covers_protected(
            "Seasonal influenza origin",
            "Flu strains studied.",
            &prot_cov,
            d_cov,
            GuardMode::BioConsistent
        ));
    }

    #[test]
    fn merge_m1_locks_top8_and_filters_missing_protected_id_hits() {
        let docs = vec![
            (String::new(), "Error ERR_500 panic".to_string()),
            (String::new(), "Router ERR_404 timeout".to_string()),
        ];
        let l0 = (100u64..110)
            .enumerate()
            .map(|(i, id)| (id, 20.0 - i as f32))
            .collect::<Vec<_>>();
        let alt = vec![(0u64, 50.0_f32), (1u64, 40.0_f32)];
        let (prot, has_dis) = extract_orig_protected_tokens("Diagnose ERR_404 timeout");
        let mut tel = GuardTelemetry::default();
        let merged = merge_m1_lock_top_p_with_docs(
            &l0,
            &alt,
            FROZEN_K_LOCK,
            FROZEN_SCALE,
            &prot,
            has_dis,
            GuardMode::BioConsistent,
            |d| (docs[d as usize].0.as_str(), docs[d as usize].1.as_str()),
            &mut tel,
        );
        assert_eq!(&merged[..8], &[100, 101, 102, 103, 104, 105, 106, 107]);
        assert!(merged[..10].contains(&1));
        assert!(!merged[..10].contains(&0));
        assert_eq!(tel.alt_candidates_checked, 2);
        assert_eq!(tel.alt_candidates_rejected, 1);
        assert_eq!(tel.queries_with_guard_rejection, 1);
    }
}
