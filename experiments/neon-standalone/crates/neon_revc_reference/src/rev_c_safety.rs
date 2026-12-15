//! Iteration 2 Pre-Validation Independent Review Repairs (`RevB`):
//! 1. Scoped biomedical disease-expression equivalence (`BioConsistentScoped` vs `StrictRevB`):
//!    bare numeric tokens (`2`, `19`, `2019`) or isolated prefixes (`sars`, `cov`) never activate
//!    disease-alias relaxation in queries and never satisfy biomedical coverage in candidate documents.
//! 2. Complete kebab-case, Rust crate name, CLI flag (`--flag`), dotted symbol (`score.rs`, `v1.2`),
//!    and compound identifier protection with contiguous span verification in candidate documents.
//! 3. Deterministic Original-Query Coverage Invariant (`OrigCovMode::{None, RewriteCredit, BlanketVerbatim}`):
//!    prevents shortened/distilled alternate queries from bypassing QPS's `coverage_floor = 0.20`
//!    merely because reducing group count lowered the required match count, while comparing
//!    rewrite-credited coverage against a blanket verbatim original-token requirement.
//!
//! Preserves original `src/lib.rs` and `FROZEN_CANDIDATE_MANIFEST.json` 100% unmodified.

use std::collections::{HashMap, HashSet};

use crate::alt_eval::{
    conservative_stem, distill_with_phrase_rewrites, gen_a1_morph_decompound,
    gen_a2_salient_distill, has_digit_or_underscore, is_stopword, qps_tokenize_plain,
    DatasetLexicon, GuardTelemetry, TOP_K,
};
use neon_lexical_substrate::MAXIMUM_QUERY_GROUPS;
use serde::{Deserialize, Serialize};

pub const QPS_COVERAGE_FLOOR: f32 = 0.20;

/// Unambiguous single-token biomedical disease/virus identifiers (never bare numbers or 3-letter acronyms).
pub const UNAMBIGUOUS_BIO_SINGLE_TOKENS: &[&str] = &["covid", "coronavirus", "cov2", "ncov"];

/// Technical / code / crate / system identifier stems that mark a 2-segment lowercase kebab-case
/// span (`seg1-seg2`) as a protected technical identifier rather than a natural-language modifier.
pub const TECHNICAL_KEBAB_MARKERS: &[&str] = &[
    "phoenix",
    "qps",
    "serde",
    "tokio",
    "cargo",
    "rustc",
    "rust",
    "crate",
    "cli",
    "api",
    "sdk",
    "ffi",
    "wasm",
    "simd",
    "json",
    "toml",
    "yaml",
    "grpc",
    "http",
    "tcp",
    "udp",
    "tls",
    "ssh",
    "sql",
    "gpu",
    "cpu",
    "ram",
    "oom",
    "eof",
    "utf",
    "sha",
    "aes",
    "rsa",
    "hmac",
    "uuid",
    "url",
    "uri",
    "dom",
    "css",
    "html",
    "xml",
    "jwt",
    "oauth",
    "libc",
    "std",
    "core",
    "alloc",
    "async",
    "futures",
    "rayon",
    "anyhow",
    "thiserror",
    "hashbrown",
    "bitflags",
    "bytemuck",
    "memchr",
    "smallvec",
    "syn",
    "quote",
    "paste",
    "blake",
    "blake3",
    "fabrique",
    "bonsai",
    "ultrabert",
    "lfm",
    "lfm3",
    "pulp",
    "zmij",
    "itoa",
    "ryu",
    "reborrow",
    "foldhash",
    "castaway",
    "shlex",
    "autocfg",
    "libm",
];

/// Audited 2-segment hyphenated phrases in `PHRASE_RULES` that are intentional lexical rewrite surfaces.
const AUDITED_PHRASE_HYPHEN_PAIRS: &[(&str, &str)] = &[
    ("after", "tax"),
    ("e", "commerce"),
    ("e", "trade"),
    ("cross", "protection"),
    ("self", "driving"),
    ("same", "sex"),
    ("covid", "19"),
    ("sars", "cov2"),
];

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum RevBGuardMode {
    /// No protected-token or original-coverage admission guard.
    None,
    /// Repaired scoped biomedical policy: requires explicit biomedical expression in query
    /// (`covid-19`, `sars-cov-2`, `sars-cov2`, `2019-ncov`, `coronavirus`, `covid`, `cov2`, `ncov`)
    /// to activate disease equivalence for that specific span only, and requires an explicit
    /// biomedical expression (never bare `2`, `19`, `2019`) in the candidate document.
    BioConsistentScoped,
    /// Repaired strict policy: every protected token and contiguous compound identifier
    /// (including `covid-19`) must appear verbatim in the candidate document.
    StrictRevB,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum OrigCovMode {
    /// No original-query coverage floor check at merge admission.
    None,
    /// Deterministic original-query coverage invariant with audited rewrite credit:
    /// `(matched_orig_groups + matched_rewrite_credited_groups) as f32 / G_orig as f32 >= 0.20`.
    /// Pure shortened queries (`A2`) and unmatched rewrites receive 0 rewrite credit and must
    /// satisfy the original query's `coverage_floor = 0.20` verbatim.
    RewriteCredit,
    /// Blanket verbatim original-token coverage requirement (`matched_orig_groups / G_orig >= 0.20`)
    /// with zero credit for phrase or morphological rewrites.
    BlanketVerbatim,
}

#[derive(Clone, Debug, Default, Serialize)]
pub struct RevBGuardTelemetry {
    pub queries_triggered: usize,
    pub queries_triggered_with_prot: usize,
    pub alt_candidates_checked: usize,
    pub alt_candidates_rejected_total: usize,
    pub alt_candidates_rejected_by_prot_id: usize,
    pub alt_candidates_rejected_by_orig_cov: usize,
    pub queries_with_guard_rejection: usize,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct RevBToken {
    pub token: String,
    pub orig: String,
    pub protected: bool,
    pub span_id: usize,
    pub in_bio_span: bool,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct ProtectedCompoundSpan {
    pub raw_surface: String,
    pub tokens: Vec<String>,
    pub is_bio_span: bool,
}

#[derive(Clone, Debug)]
pub struct QueryProtectionProfile {
    pub orig_tokens: Vec<String>,
    /// Protected single tokens that are NOT covered by a scoped biomedical span.
    pub non_bio_protected_tokens: Vec<String>,
    /// Protected single tokens that belong ONLY to an explicit biomedical span.
    pub bio_only_protected_tokens: Vec<String>,
    /// Multi-token protected compound spans (`phoenix-lexical-qps`, `UB-44`, `v1.2`, `--coverage-floor`, `score.rs`).
    pub compound_spans: Vec<ProtectedCompoundSpan>,
    /// True iff the query contains at least one explicit biomedical disease mention.
    pub has_explicit_bio_mention: bool,
    /// Minimum number of original query groups required by QPS `coverage_floor = 0.20`.
    pub min_required_orig_groups: usize,
}

#[inline]
pub fn min_groups_for_coverage_floor(g_orig: usize) -> usize {
    if g_orig == 0 {
        return 0;
    }
    for m in 1..=g_orig {
        if (m as f32) / (g_orig as f32) >= QPS_COVERAGE_FLOOR {
            return m;
        }
    }
    g_orig
}

#[inline]
fn is_unambiguous_bio_single(tok: &str) -> bool {
    UNAMBIGUOUS_BIO_SINGLE_TOKENS.contains(&tok)
}

#[inline]
fn is_audited_phrase_hyphen_pair(a: &str, b: &str) -> bool {
    AUDITED_PHRASE_HYPHEN_PAIRS.contains(&(a, b))
}

#[inline]
fn is_all_caps_word(orig: &str) -> bool {
    let mut alpha_cnt = 0usize;
    for c in orig.chars() {
        if c.is_ascii_alphabetic() {
            if !c.is_ascii_uppercase() {
                return false;
            }
            alpha_cnt += 1;
        }
    }
    alpha_cnt >= 2
}

/// Mark token positions in `tokens` that belong to an explicit audited biomedical expression:
/// - `["covid", "19"]`
/// - `["sars", "cov", "2"]`
/// - `["sars", "cov2"]`
/// - `["2019", "ncov"]`
/// - standalone `"covid" | "coronavirus" | "cov2" | "ncov"`
pub fn mark_explicit_biomedical_spans(tokens: &mut [RevBToken]) -> bool {
    let n = tokens.len();
    let mut any_bio = false;
    let mut i = 0usize;
    while i < n {
        let t0 = tokens[i].token.as_str();
        if i + 2 < n && t0 == "sars" && tokens[i + 1].token == "cov" && tokens[i + 2].token == "2" {
            tokens[i].in_bio_span = true;
            tokens[i + 1].in_bio_span = true;
            tokens[i + 2].in_bio_span = true;
            any_bio = true;
            i += 3;
            continue;
        }
        if i + 1 < n
            && ((t0 == "covid" && tokens[i + 1].token == "19")
                || (t0 == "sars" && tokens[i + 1].token == "cov2")
                || (t0 == "2019" && tokens[i + 1].token == "ncov"))
        {
            tokens[i].in_bio_span = true;
            tokens[i + 1].in_bio_span = true;
            any_bio = true;
            i += 2;
            continue;
        }
        if is_unambiguous_bio_single(t0) {
            tokens[i].in_bio_span = true;
            any_bio = true;
        }
        i += 1;
    }
    any_bio
}

/// Tokenize query and build a complete `QueryProtectionProfile` capturing:
/// - digits, underscores, all-caps prefixes, mixed-case symbols (`ERR_404`, `UB-44`, `V2.01`, `SearchScratch`),
/// - CLI flags (`--coverage-floor`, `-v`),
/// - dotted identifiers/filenames/versions (`score.rs`, `Cargo.toml`, `v1.2`),
/// - multi-segment kebab-case crate/module identifiers (`phoenix-lexical-qps`, `phoenix-memory-coordinator`)
///   and 2-segment technical kebab-case identifiers (`serde-json`, `phoenix-native`),
/// - scoped biomedical spans (`COVID-19`, `SARS-CoV-2`, `coronavirus`, `2019-nCoV`).
pub fn analyze_query_protection(text: &str) -> QueryProtectionProfile {
    let mut tokens: Vec<RevBToken> = Vec::new();
    let mut raw_spans: Vec<(usize, String, Vec<String>, bool)> = Vec::new();
    let mut rest = text;
    let mut span_counter = 0usize;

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

            // Detect leading CLI flag (`-v`, `--coverage-floor`) before trimming `-` and `.`
            let is_cli_flag = (raw_span.starts_with("--")
                && raw_span.len() > 2
                && raw_span.as_bytes()[2].is_ascii_alphabetic())
                || (raw_span.starts_with('-')
                    && !raw_span.starts_with("--")
                    && raw_span.len() > 1
                    && raw_span.as_bytes()[1].is_ascii_alphabetic());

            let span = raw_span.trim_matches(|c| c == '-' || c == '.');
            if span.is_empty() {
                continue;
            }

            let has_internal_dot = span.contains('.');
            let has_internal_hyphen = span.contains('-');
            let span_has_digit_or_us = span.chars().any(|c| c.is_ascii_digit() || c == '_');

            // Extract sub-tokens within this punctuation-connected span
            let mut sub_origs: Vec<&str> = Vec::new();
            let mut sub_lowers: Vec<String> = Vec::new();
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
                    sub_origs.push(orig);
                    sub_lowers.push(lower);
                } else {
                    srest = &srest[c0.len_utf8()..];
                }
            }

            if sub_lowers.is_empty() {
                continue;
            }

            // Stop once we hit MAXIMUM_QUERY_GROUPS = 128
            if tokens.len() >= MAXIMUM_QUERY_GROUPS {
                break;
            }
            let avail = MAXIMUM_QUERY_GROUPS - tokens.len();
            if sub_lowers.len() > avail {
                sub_origs.truncate(avail);
                sub_lowers.truncate(avail);
            }

            // Dotted identifier / version / filename (e.g. `v1.2`, `V2.01`, `score.rs`, `Cargo.toml`),
            // excluding single-letter natural-language initialisms like `U.S.`, `I.Q.`, `a.m.`, `p.m.`.
            let is_dotted_technical_id = has_internal_dot
                && sub_lowers.len() >= 2
                && (span_has_digit_or_us || sub_lowers.iter().all(|s| s.chars().count() >= 2));

            // Check whether a hyphenated span is a technical kebab-case ID / crate name:
            // - 3+ pure-alphabetic segments without English stopword connectors (e.g. `phoenix-lexical-qps`,
            //   `phoenix-memory-coordinator`, `my-custom-crate`, unlike `state-of-the-art`), OR
            // - 3+ digit/underscore-bearing technical kebab identifiers starting with a pure-alphabetic
            //   segment >= 2 chars, with >= 2 alpha-bearing segments, no stopwords or prose unit words,
            //   and either a mixed alpha+digit/underscore segment (`v3`, `lfm3`, `rc1`) or a trailing
            //   numeric segment (`-01`, `-2025`, `-3`) — e.g. `checkpoint-seal-v3`, `shard-worker-01`,
            //   `policy-v2-gate`, `bonsai-lfm3-09`, while excluding ordinary hyphenated prose
            //   (`6-year-old`, `14-year-old`, `10-minute-walk`, `2020-03-15`, `phase-2-trial`, `sars-cov-2`), OR
            // - 2+ segments containing a known technical/code/crate marker (`serde-json`, `phoenix-native`)
            //   and not an audited phrase-rewrite pair (`after-tax`, `self-driving`, etc.).
            let is_kebab_technical_id = if has_internal_hyphen && sub_lowers.len() >= 2 {
                let is_sars_cov_2 = sub_lowers.len() == 3
                    && sub_lowers[0] == "sars"
                    && sub_lowers[1] == "cov"
                    && sub_lowers[2] == "2";
                let is_bio_hyphen_compound = sub_lowers
                    .iter()
                    .any(|s| matches!(s.as_str(), "covid" | "ncov" | "coronavirus"));
                let is_audited_pair = sub_lowers.len() == 2
                    && is_audited_phrase_hyphen_pair(&sub_lowers[0], &sub_lowers[1]);
                if is_sars_cov_2 || is_bio_hyphen_compound || is_audited_pair {
                    false
                } else if sub_lowers
                    .iter()
                    .any(|s| TECHNICAL_KEBAB_MARKERS.contains(&s.as_str()))
                {
                    true
                } else if sub_lowers.len() >= 3 {
                    let has_stopword_seg = sub_lowers.iter().any(|s| is_stopword(s));
                    if !span_has_digit_or_us {
                        let all_alpha_ge2 = sub_lowers
                            .iter()
                            .all(|s| s.chars().count() >= 2 && s.chars().all(char::is_alphabetic));
                        !has_stopword_seg && all_alpha_ge2
                    } else {
                        const PROSE_UNIT_SEGS: &[&str] = &[
                            "year", "years", "month", "months", "week", "weeks", "day", "days",
                            "hour", "hours", "minute", "minutes", "second", "seconds", "old",
                            "olds", "foot", "feet", "inch", "inches", "mile", "miles", "meter",
                            "meters", "star", "stars", "bedroom", "bedrooms", "person", "story",
                            "stories", "best", "top", "worst", "free",
                        ];
                        let first_is_alpha_ge2 = sub_lowers[0].chars().count() >= 2
                            && sub_lowers[0].chars().all(char::is_alphabetic);
                        let alpha_bearing_segs = sub_lowers
                            .iter()
                            .filter(|s| {
                                s.chars().count() >= 2 && s.chars().any(char::is_alphabetic)
                            })
                            .count();
                        let has_prose_unit = sub_lowers
                            .iter()
                            .any(|s| PROSE_UNIT_SEGS.contains(&s.as_str()));
                        let has_tech_alnum_or_trailing_num = sub_lowers.iter().any(|s| {
                            let has_d = s.chars().any(|c| c.is_ascii_digit());
                            let has_a = s.chars().any(char::is_alphabetic);
                            let has_u = s.contains('_');
                            (has_d && has_a) || has_u
                        }) || sub_lowers
                            .last()
                            .map(|s| !s.is_empty() && s.chars().all(|c| c.is_ascii_digit()))
                            .unwrap_or(false);

                        !has_stopword_seg
                            && !has_prose_unit
                            && first_is_alpha_ge2
                            && alpha_bearing_segs >= 2
                            && has_tech_alnum_or_trailing_num
                    }
                } else {
                    false
                }
            } else {
                false
            };

            // Upper-prefix + digit/underscore compound ID (e.g. `UB-44`, `UB-19`, `PR-1842`, `FF-LFM3-09`, `COVID-19`)
            let is_upper_digit_compound = sub_lowers.len() >= 2
                && span_has_digit_or_us
                && sub_origs
                    .iter()
                    .zip(sub_lowers.iter())
                    .all(|(o, l)| has_digit_or_underscore(l) || is_all_caps_word(o));

            let span_is_compound_protected = is_cli_flag
                || is_dotted_technical_id
                || is_kebab_technical_id
                || is_upper_digit_compound;

            let span_id = span_counter;
            span_counter += 1;

            for (orig, lower) in sub_origs.iter().zip(sub_lowers.iter()) {
                let tok_has_digit_or_us = has_digit_or_underscore(lower);
                let is_upper_prefix = span_has_digit_or_us && is_all_caps_word(orig);
                let tok_protected =
                    tok_has_digit_or_us || is_upper_prefix || span_is_compound_protected;
                tokens.push(RevBToken {
                    token: lower.clone(),
                    orig: (*orig).to_string(),
                    protected: tok_protected,
                    span_id,
                    in_bio_span: false,
                });
            }

            if span_is_compound_protected {
                raw_spans.push((span_id, span.to_string(), sub_lowers, false));
            }
        } else {
            rest = &rest[first_ch.len_utf8()..];
        }
    }

    let has_explicit_bio_mention = mark_explicit_biomedical_spans(&mut tokens);

    // Determine which protected single tokens appear outside biomedical spans vs only inside bio spans
    let mut non_bio_prot: Vec<String> = Vec::new();
    let mut non_bio_seen: HashSet<String> = HashSet::new();
    let mut bio_prot_candidates: Vec<String> = Vec::new();
    for t in &tokens {
        if t.protected {
            if !t.in_bio_span {
                if non_bio_seen.insert(t.token.clone()) {
                    non_bio_prot.push(t.token.clone());
                }
            } else if !bio_prot_candidates.contains(&t.token) {
                bio_prot_candidates.push(t.token.clone());
            }
        }
    }
    let bio_only_protected_tokens: Vec<String> = bio_prot_candidates
        .into_iter()
        .filter(|tok| !non_bio_seen.contains(tok))
        .collect();

    // Tag compound spans as biomedical iff every token in that span has `in_bio_span == true`
    let mut compound_spans = Vec::new();
    for (sid, surface, sub_toks, _) in raw_spans {
        let all_in_bio = tokens
            .iter()
            .filter(|t| t.span_id == sid)
            .all(|t| t.in_bio_span);
        if sub_toks.len() >= 2 || !all_in_bio {
            compound_spans.push(ProtectedCompoundSpan {
                raw_surface: surface,
                tokens: sub_toks,
                is_bio_span: all_in_bio,
            });
        }
    }

    let orig_tokens: Vec<String> = tokens.iter().map(|t| t.token.clone()).collect();
    let min_required_orig_groups = min_groups_for_coverage_floor(orig_tokens.len());

    QueryProtectionProfile {
        orig_tokens,
        non_bio_protected_tokens: non_bio_prot,
        bio_only_protected_tokens,
        compound_spans,
        has_explicit_bio_mention,
        min_required_orig_groups,
    }
}

/// Compute a boolean mask over `doc_tokens` marking which token positions belong to an explicit
/// biomedical mention (`covid[- ]19`, `sars[- ]cov[- ]2`, `sars[- ]cov2`, `2019[- ]ncov`,
/// `covid`, `coronavirus`, `cov2`, `ncov`), and whether any explicit biomedical mention exists.
pub fn compute_doc_biomedical_mask(doc_tokens: &[String]) -> (Vec<bool>, bool) {
    let n = doc_tokens.len();
    let mut mask = vec![false; n];
    let mut any_bio = false;
    let mut i = 0usize;
    while i < n {
        let t = doc_tokens[i].as_str();
        if i + 2 < n && t == "sars" && doc_tokens[i + 1] == "cov" && doc_tokens[i + 2] == "2" {
            mask[i] = true;
            mask[i + 1] = true;
            mask[i + 2] = true;
            any_bio = true;
            i += 3;
            continue;
        }
        if i + 1 < n
            && ((t == "covid" && doc_tokens[i + 1] == "19")
                || (t == "sars" && doc_tokens[i + 1] == "cov2")
                || (t == "2019" && doc_tokens[i + 1] == "ncov"))
        {
            mask[i] = true;
            mask[i + 1] = true;
            any_bio = true;
            i += 2;
            continue;
        }
        if is_unambiguous_bio_single(t) {
            mask[i] = true;
            any_bio = true;
        }
        i += 1;
    }
    (mask, any_bio)
}

/// Check whether a tokenized document (`doc_tokens`) contains an explicit biomedical mention:
/// - single token `"covid" | "coronavirus" | "cov2" | "ncov"`, OR
/// - contiguous token sequence `["covid", "19"]`, `["sars", "cov", "2"]`, `["sars", "cov2"]`, or `["2019", "ncov"]`.
/// Bare numbers (`"2"`, `"19"`, `"2019"`) or standalone `"sars"` / `"cov"` NEVER satisfy this predicate.
pub fn doc_tokens_have_explicit_biomedical_mention(doc_tokens: &[String]) -> bool {
    compute_doc_biomedical_mask(doc_tokens).1
}

/// Check whether `doc_tokens` contains a protected compound span `[t_1, ..., t_m]`:
/// matches either as a contiguous subsequence `[t_1, ..., t_m]` in `doc_tokens`,
/// or as a single underscore-joined (`t_1_..._t_m`) or concatenated (`t_1...t_m`) token.
pub fn doc_tokens_cover_compound_span(doc_tokens: &[String], span_tokens: &[String]) -> bool {
    if span_tokens.is_empty() {
        return true;
    }
    if span_tokens.len() == 1 {
        return doc_tokens.iter().any(|dt| dt == &span_tokens[0]);
    }
    let m = span_tokens.len();
    if doc_tokens.len() >= m {
        for window in doc_tokens.windows(m) {
            if window == span_tokens {
                return true;
            }
        }
    }
    let underscore_joined = span_tokens.join("_");
    let concat_joined = span_tokens.join("");
    doc_tokens
        .iter()
        .any(|dt| dt == &underscore_joined || dt == &concat_joined)
}

/// Extract lowercase alphanumeric+underscore tokens from document `title` and `body`
/// (with a lightweight boundary marker `""` between title and body so compounds don't bridge fields).
pub fn tokenize_doc_fields(title: &str, body: &str) -> Vec<String> {
    let mut out = qps_tokenize_plain(title);
    if !out.is_empty() && !body.is_empty() {
        out.push(String::new());
    }
    out.extend(qps_tokenize_plain(body));
    out
}

/// Verify whether a candidate document (`title`, `body`) satisfies all protected-token and
/// compound-identifier requirements under `RevBGuardMode`.
pub fn doc_covers_protected_rev_b(
    title: &str,
    body: &str,
    profile: &QueryProtectionProfile,
    mode: RevBGuardMode,
) -> bool {
    if mode == RevBGuardMode::None {
        return true;
    }
    let has_any_req = !profile.non_bio_protected_tokens.is_empty()
        || !profile.bio_only_protected_tokens.is_empty()
        || !profile.compound_spans.is_empty();
    if !has_any_req {
        return true;
    }

    let doc_tokens = tokenize_doc_fields(title, body);
    doc_covers_protected_from_tokens(&doc_tokens, profile, mode)
}

pub fn doc_covers_protected_from_tokens(
    doc_tokens: &[String],
    profile: &QueryProtectionProfile,
    mode: RevBGuardMode,
) -> bool {
    if mode == RevBGuardMode::None {
        return true;
    }

    let (doc_bio_mask, doc_has_bio) = compute_doc_biomedical_mask(doc_tokens);

    // 1. Every non-biomedical protected token must appear verbatim in the document OUTSIDE
    //    any biomedical disease-alias span (so e.g. the `2` inside `SARS-CoV-2` cannot falsely
    //    satisfy an unrelated `phase 2` or `v1.2` requirement).
    for req_tok in &profile.non_bio_protected_tokens {
        let found = doc_tokens.iter().enumerate().any(|(idx, dt)| {
            !doc_bio_mask[idx]
                && (dt == req_tok || (dt.contains('_') && dt.split('_').any(|sub| sub == req_tok)))
        });
        if !found {
            return false;
        }
    }

    // 2. Biomedical protected tokens:
    //    - In StrictRevB: must appear verbatim in the document.
    //    - In BioConsistentScoped: satisfied iff the document contains an explicit biomedical mention.
    if !profile.bio_only_protected_tokens.is_empty() {
        match mode {
            RevBGuardMode::StrictRevB => {
                for req_tok in &profile.bio_only_protected_tokens {
                    if !doc_tokens.iter().any(|dt| dt == req_tok) {
                        return false;
                    }
                }
            }
            RevBGuardMode::BioConsistentScoped => {
                if !doc_has_bio {
                    return false;
                }
            }
            RevBGuardMode::None => {}
        }
    }

    // 3. Multi-token compound spans (`phoenix-lexical-qps`, `UB-44`, `v1.2`, `--coverage-floor`, `score.rs`):
    //    must appear as a contiguous span (or underscore/concatenated equivalent) in the document.
    for span in &profile.compound_spans {
        if span.is_bio_span && mode == RevBGuardMode::BioConsistentScoped {
            if !doc_has_bio {
                return false;
            }
        } else if !doc_tokens_cover_compound_span(doc_tokens, &span.tokens) {
            return false;
        }
    }

    true
}

/// Precomputed mapping of original query groups to any non-original rewrite tokens generated
/// by `A123_Combined_CPU` (`A1` morphological siblings / decompounding or `A3` phrase rules),
/// used by `OrigCovMode::RewriteCredit`.
#[derive(Clone, Debug)]
pub struct QueryRewriteCoverageMap {
    /// Original query group tokens (`1..=128`).
    pub orig_tokens: Vec<String>,
    /// Minimum required original groups `ceil(0.20 * G_orig)`.
    pub min_required_orig_groups: usize,
    /// Conservative stems of `orig_tokens` for fast morphological sibling attribution.
    pub orig_stems: Vec<String>,
    /// All non-original tokens introduced across the query's generated alternates.
    pub alt_new_tokens: Vec<String>,
    /// Whether the query contains an explicit biomedical mention and generated a bio rewrite.
    pub has_bio_rewrite: bool,
}

impl QueryRewriteCoverageMap {
    pub fn build(profile: &QueryProtectionProfile, alt_queries: &[String]) -> Self {
        let orig_set: HashSet<&str> = profile.orig_tokens.iter().map(|s| s.as_str()).collect();
        let orig_stems: Vec<String> = profile
            .orig_tokens
            .iter()
            .map(|t| conservative_stem(t))
            .collect();
        let mut alt_new_tokens: Vec<String> = Vec::new();
        for alt in alt_queries {
            for tok in qps_tokenize_plain(alt) {
                if !orig_set.contains(tok.as_str()) && !alt_new_tokens.contains(&tok) {
                    alt_new_tokens.push(tok);
                }
            }
        }
        let has_bio_rewrite = profile.has_explicit_bio_mention
            && alt_new_tokens.iter().any(|t| {
                matches!(
                    t.as_str(),
                    "covid" | "sars" | "cov" | "cov2" | "coronavirus" | "ncov"
                )
            });

        Self {
            orig_tokens: profile.orig_tokens.clone(),
            min_required_orig_groups: profile.min_required_orig_groups,
            orig_stems,
            alt_new_tokens,
            has_bio_rewrite,
        }
    }
}

/// Evaluate whether `doc_tokens` satisfies the deterministic Original-Query Coverage Invariant:
/// - `OrigCovMode::None`: always true.
/// - `OrigCovMode::BlanketVerbatim`: requires at least `min_required_orig_groups` of `orig_tokens`
///   to appear verbatim in `doc_tokens` (`M_verbatim / G_orig >= 0.20`).
/// - `OrigCovMode::RewriteCredit`: counts verbatim original query groups matched in `doc_tokens`,
///   plus credits unmatched original query groups ONLY when `doc_tokens` actually contains a
///   generated non-original rewrite token (`alt_new_tokens`) that replaced them:
///   * morphological sibling (`conservative_stem(new_tok) == orig_stems[g]`),
///   * explicit biomedical rewrite (`has_bio_rewrite` and doc has explicit biomedical mention), or
///   * audited phrase/compound rewrite token present in `doc_tokens` (each matched non-original
///     rewrite token in `doc_tokens` can credit up to 2 unmatched original phrase groups).
///   When a shortened query introduces no new tokens (`A2_Salient_Distill`) or the document matches
///   none of `alt_new_tokens` (e.g. `phx_dev_16`), rewrite credit is strictly `0` and the document
///   must satisfy `M_verbatim / G_orig >= 0.20`.
pub fn doc_meets_orig_coverage_floor(
    doc_tokens: &[String],
    cov_map: &QueryRewriteCoverageMap,
    mode: OrigCovMode,
) -> bool {
    if mode == OrigCovMode::None || cov_map.orig_tokens.is_empty() {
        return true;
    }

    let doc_set: HashSet<&str> = doc_tokens
        .iter()
        .filter(|s| !s.is_empty())
        .map(|s| s.as_str())
        .collect();

    let g_orig = cov_map.orig_tokens.len();
    let mut covered_group = vec![false; g_orig];
    let mut matched_groups = 0usize;

    for (g, tok) in cov_map.orig_tokens.iter().enumerate() {
        if doc_set.contains(tok.as_str()) {
            covered_group[g] = true;
            matched_groups += 1;
        }
    }

    if matched_groups >= cov_map.min_required_orig_groups {
        return true;
    }

    if mode == OrigCovMode::BlanketVerbatim || cov_map.alt_new_tokens.is_empty() {
        return false;
    }

    // RewriteCredit mode: check whether the candidate document actually matched any generated
    // non-original rewrite token from `alt_new_tokens`.
    let matched_new_tokens: Vec<&str> = cov_map
        .alt_new_tokens
        .iter()
        .filter(|nt| doc_set.contains(nt.as_str()))
        .map(|s| s.as_str())
        .collect();

    if matched_new_tokens.is_empty() {
        return false;
    }

    // 1. Morphological sibling credit: a matched new token sharing `conservative_stem` with an
    //    unmatched original group credits that group.
    let mut uncredited_new_tokens = 0usize;
    for &nt in &matched_new_tokens {
        let nt_stem = conservative_stem(nt);
        let mut credited_morph = false;
        for g in 0..g_orig {
            if !covered_group[g] && cov_map.orig_stems[g] == nt_stem && nt_stem.len() >= 3 {
                covered_group[g] = true;
                matched_groups += 1;
                credited_morph = true;
                break;
            }
        }
        if !credited_morph {
            uncredited_new_tokens += 1;
        }
    }

    if matched_groups >= cov_map.min_required_orig_groups {
        return true;
    }

    // 2. Biomedical phrase rewrite credit: if the query had an explicit biomedical mention
    //    and the document has an explicit biomedical mention, credit unmatched bio groups.
    if cov_map.has_bio_rewrite && doc_tokens_have_explicit_biomedical_mention(doc_tokens) {
        let bio_credit = 2usize.min(g_orig.saturating_sub(matched_groups));
        matched_groups += bio_credit;
        if matched_groups >= cov_map.min_required_orig_groups {
            return true;
        }
    }

    // 3. Audited phrase rewrite credit (e.g. `"out of memory" -> "oom"` replaces 3 groups with 1 token;
    //    `"gave up" -> "aborted"` replaces 2 groups with 1 token): each matched non-morph phrase
    //    replacement token credits up to 2 unmatched original phrase groups (3 for `"oom"` / `"nlp"` / `"none"`).
    if uncredited_new_tokens > 0 {
        let mut phrase_credit = 0usize;
        for &nt in &matched_new_tokens {
            if matches!(nt, "oom" | "nlp" | "none") {
                phrase_credit += 3;
            } else {
                phrase_credit += 2;
            }
        }
        matched_groups = (matched_groups + phrase_credit).min(g_orig);
    }

    matched_groups >= cov_map.min_required_orig_groups
}

/// Repaired `A123_Combined_CPU` generator (`RevB`) that scopes `allow_named_disease_aliases`
/// in `A3_Phrase_Term_Bio` strictly to queries containing an explicit biomedical mention
/// (`profile.has_explicit_bio_mention`), preventing bare numeric tokens (`2`, `19`, `2019`)
/// from ever activating disease-alias relaxation during phrase rewriting or query validation.
pub fn gen_a123_combined_rev_b(orig_text: &str, ds_lex: &DatasetLexicon) -> Vec<String> {
    let profile = analyze_query_protection(orig_text);
    let allow_bio = profile.has_explicit_bio_mention;

    let mut comb: Vec<String> = Vec::with_capacity(2);
    let a3 = distill_with_phrase_rewrites(orig_text, ds_lex, allow_bio);
    if let Some(first_a3) = a3.into_iter().next() {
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

/// Rank-locked `M1_LockTopP` merge with integrated `RevB` protected-identifier guard AND
/// deterministic original-query coverage floor invariant.
pub fn merge_m1_lock_top_p_rev_b<'a, F>(
    l0: &[(u64, f32)],
    alt: &[(u64, f32)],
    k_lock: usize,
    scale: f32,
    profile: &QueryProtectionProfile,
    cov_map: &QueryRewriteCoverageMap,
    guard_mode: RevBGuardMode,
    orig_cov_mode: OrigCovMode,
    mut doc_text_fn: F,
    telemetry: &mut RevBGuardTelemetry,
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

    let has_prot = guard_mode != RevBGuardMode::None
        && (!profile.non_bio_protected_tokens.is_empty()
            || !profile.bio_only_protected_tokens.is_empty()
            || !profile.compound_spans.is_empty());
    let check_cov = orig_cov_mode != OrigCovMode::None && cov_map.min_required_orig_groups > 1;

    if !alt.is_empty() {
        telemetry.queries_triggered += 1;
        if has_prot {
            telemetry.queries_triggered_with_prot += 1;
        }
    }

    let mut rejected_this_q = 0usize;

    for &(d, s) in alt {
        if locked.contains(&d) {
            continue;
        }
        if has_prot || check_cov {
            telemetry.alt_candidates_checked += 1;
            let (title, body) = doc_text_fn(d);
            let doc_tokens = tokenize_doc_fields(title, body);

            if has_prot && !doc_covers_protected_from_tokens(&doc_tokens, profile, guard_mode) {
                telemetry.alt_candidates_rejected_total += 1;
                telemetry.alt_candidates_rejected_by_prot_id += 1;
                rejected_this_q += 1;
                continue;
            }
            if check_cov && !doc_meets_orig_coverage_floor(&doc_tokens, cov_map, orig_cov_mode) {
                telemetry.alt_candidates_rejected_total += 1;
                telemetry.alt_candidates_rejected_by_orig_cov += 1;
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

/// Convert `RevBGuardTelemetry` into `GuardTelemetry` for schema-compatible summary tables.
impl From<&RevBGuardTelemetry> for GuardTelemetry {
    fn from(t: &RevBGuardTelemetry) -> Self {
        Self {
            queries_triggered_with_prot: t.queries_triggered_with_prot,
            alt_candidates_checked: t.alt_candidates_checked,
            alt_candidates_rejected: t.alt_candidates_rejected_total,
            queries_with_guard_rejection: t.queries_with_guard_rejection,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::alt_eval::{doc_covers_protected, extract_orig_protected_tokens, GuardMode};

    #[test]
    fn audit_item_1_bare_numbers_2_19_2019_expose_v1_and_are_fixed_in_rev_b() {
        // Counterexample 1: Version `v1.2` vs document with `v1.4` and `2019`
        let q1 = "Verify kernel ABI compatibility for release v1.2 in router";
        let d1 = "Kernel ABI compatibility for release v1.4 in router updated in 2019.";
        let (v1_prot1, v1_dis1) = extract_orig_protected_tokens(q1);
        assert!(v1_dis1, "V1 falsely treats '2' in v1.2 as a disease token");
        assert!(
            doc_covers_protected("", d1, &v1_prot1, v1_dis1, GuardMode::BioConsistent),
            "V1 BioConsistent falsely admits v1.4 + 2019 doc for v1.2 query"
        );
        let prof1 = analyze_query_protection(q1);
        assert!(!prof1.has_explicit_bio_mention);
        assert!(!doc_covers_protected_rev_b(
            "",
            d1,
            &prof1,
            RevBGuardMode::BioConsistentScoped
        ));
        assert!(doc_covers_protected_rev_b(
            "",
            "Kernel ABI compatibility for release v1.2 in router.",
            &prof1,
            RevBGuardMode::BioConsistentScoped
        ));

        // Counterexample 2: Year `2019` vs document with bare `2`
        let q2 = "Audit security incident logs from 2019 for authentication gateway";
        let d2 = "Authentication gateway incident log: 2 failed login attempts in 2024.";
        let (v1_prot2, v1_dis2) = extract_orig_protected_tokens(q2);
        assert!(v1_dis2);
        assert!(doc_covers_protected(
            "",
            d2,
            &v1_prot2,
            v1_dis2,
            GuardMode::BioConsistent
        ));
        let prof2 = analyze_query_protection(q2);
        assert!(!prof2.has_explicit_bio_mention);
        assert!(!doc_covers_protected_rev_b(
            "",
            d2,
            &prof2,
            RevBGuardMode::BioConsistentScoped
        ));

        // Counterexample 3: Identifier `UB-19` vs document with `UB-44` and `2`
        let q3 = "Verify head parameters for UB-19 in router";
        let d3 = "UB-44 uses 2 head parameters in router.";
        let (v1_prot3, v1_dis3) = extract_orig_protected_tokens(q3);
        assert!(v1_dis3);
        assert!(doc_covers_protected(
            "",
            d3,
            &v1_prot3,
            v1_dis3,
            GuardMode::BioConsistent
        ));
        let prof3 = analyze_query_protection(q3);
        assert!(!prof3.has_explicit_bio_mention);
        assert!(!doc_covers_protected_rev_b(
            "",
            d3,
            &prof3,
            RevBGuardMode::BioConsistentScoped
        ));

        // Counterexample 4: Genuine `COVID-19` query vs unrelated document containing bare `2`
        let q4 = "what is the origin of COVID-19";
        let d4 = "Chapter 2 describes the origin of distributed consensus protocols.";
        let (v1_prot4, v1_dis4) = extract_orig_protected_tokens(q4);
        assert!(doc_covers_protected(
            "",
            d4,
            &v1_prot4,
            v1_dis4,
            GuardMode::BioConsistent
        ));
        let prof4 = analyze_query_protection(q4);
        assert!(prof4.has_explicit_bio_mention);
        assert!(!doc_covers_protected_rev_b(
            "",
            d4,
            &prof4,
            RevBGuardMode::BioConsistentScoped
        ));
        assert!(doc_covers_protected_rev_b(
            "Origin of SARS-CoV-2",
            "Genetic analysis of coronavirus.",
            &prof4,
            RevBGuardMode::BioConsistentScoped
        ));

        // Counterexample 5: Mixed `COVID-19` + unrelated `phase 2` in same query
        let q5 = "COVID-19 vaccine efficacy in phase 2 trial";
        let d5 = "SARS-CoV-2 vaccine efficacy in phase 3 clinical trial.";
        let (v1_prot5, v1_dis5) = extract_orig_protected_tokens(q5);
        assert!(doc_covers_protected(
            "",
            d5,
            &v1_prot5,
            v1_dis5,
            GuardMode::BioConsistent
        ));
        let prof5 = analyze_query_protection(q5);
        assert!(prof5.has_explicit_bio_mention);
        assert_eq!(prof5.non_bio_protected_tokens, vec!["2".to_string()]);
        assert!(!doc_covers_protected_rev_b(
            "",
            d5,
            &prof5,
            RevBGuardMode::BioConsistentScoped
        ));
    }

    #[test]
    fn audit_item_2_kebab_cli_dotted_compounds_and_orig_coverage_floor_invariant() {
        // 1. phx_dev_16: `phoenix-lexical-qps` vs `phoenix-memory-coordinator`
        let q16 = "Which module depends on phoenix-lexical-qps?";
        let d16 = "phoenix-memory-coordinator supports UI rendering.";
        let prof16 = analyze_query_protection(q16);
        assert_eq!(prof16.compound_spans.len(), 1);
        assert_eq!(
            prof16.compound_spans[0].tokens,
            vec!["phoenix", "lexical", "qps"]
        );
        assert!(!doc_covers_protected_rev_b(
            "",
            d16,
            &prof16,
            RevBGuardMode::BioConsistentScoped
        ));

        // Also verify OrigCov independently blocks phx_dev_16 (1/7 = 0.1429 < 0.20)
        let alts16 = vec![
            "module depends phoenix lexical qps".to_string(),
            "module depending phoenix lexical qps".to_string(),
        ];
        let cmap16 = QueryRewriteCoverageMap::build(&prof16, &alts16);
        let d16_toks = tokenize_doc_fields("", d16);
        assert!(!doc_meets_orig_coverage_floor(
            &d16_toks,
            &cmap16,
            OrigCovMode::RewriteCredit
        ));

        // 2. Underlying mechanism test with ZERO identifiers: 6-group plain English query shortened to 4 groups
        let q_plain = "Which service depends on memory allocation?";
        let d_plain_distractor = "Shared memory buffer pools improve rendering throughput.";
        let prof_plain = analyze_query_protection(q_plain);
        assert!(prof_plain.non_bio_protected_tokens.is_empty());
        assert_eq!(prof_plain.min_required_orig_groups, 2); // ceil(0.20 * 6) = 2
        let cmap_plain = QueryRewriteCoverageMap::build(
            &prof_plain,
            &["service depends memory allocation".to_string()],
        );
        let d_plain_toks = tokenize_doc_fields("", d_plain_distractor);
        assert!(!doc_meets_orig_coverage_floor(
            &d_plain_toks,
            &cmap_plain,
            OrigCovMode::RewriteCredit
        ));

        // 3. Legitimate phrase rewrite `"out of memory" -> "oom"` on a 6-group query where doc only matches `"oom"`
        let q_oom = "Why did compaction go out of memory?";
        let d_oom_only = "Shard crashed with OOM during startup.";
        let prof_oom = analyze_query_protection(q_oom);
        let cmap_oom =
            QueryRewriteCoverageMap::build(&prof_oom, &["compaction go oom".to_string()]);
        let d_oom_toks = tokenize_doc_fields("", d_oom_only);
        assert!(
            doc_meets_orig_coverage_floor(&d_oom_toks, &cmap_oom, OrigCovMode::RewriteCredit),
            "RewriteCredit credits 'oom' for the 3-group phrase 'out of memory'"
        );
        assert!(
            !doc_meets_orig_coverage_floor(&d_oom_toks, &cmap_oom, OrigCovMode::BlanketVerbatim),
            "BlanketVerbatim rejects legitimate phrase rewrite when doc has 0 verbatim original tokens"
        );

        // 4. CLI flags, dotted filenames, 2-segment technical crates, and split compound IDs
        let prof_cli = analyze_query_protection("How does --coverage-floor affect pruning?");
        assert!(!doc_covers_protected_rev_b(
            "",
            "Pruning uses --coverage-exponent at floor level.",
            &prof_cli,
            RevBGuardMode::BioConsistentScoped
        ));
        assert!(doc_covers_protected_rev_b(
            "",
            "Set coverage_floor in QpsConfig.",
            &prof_cli,
            RevBGuardMode::BioConsistentScoped
        ));

        let prof_dot = analyze_query_protection("Where is score.rs invoked?");
        assert!(!doc_covers_protected_rev_b(
            "",
            "Benchmark script score.py plots rs metrics.",
            &prof_dot,
            RevBGuardMode::BioConsistentScoped
        ));
        assert!(doc_covers_protected_rev_b(
            "",
            "Positional coherence is computed in score.rs.",
            &prof_dot,
            RevBGuardMode::BioConsistentScoped
        ));

        let prof_ub44 = analyze_query_protection("Verify head parameters for UB-44 in router.");
        assert!(!doc_covers_protected_rev_b(
            "",
            "Router table UB-12 was benchmarked across 44 worker threads.",
            &prof_ub44,
            RevBGuardMode::BioConsistentScoped
        ));
    }

    #[test]
    fn rev_c_repairs_digit_bearing_three_segment_kebab_without_over_protecting_prose() {
        // 1. Positive classification: digit-bearing 3+ segment technical kebab identifiers
        for (q, expected_span) in [
            (
                "Does background compaction supersede checkpoint-seal-v3?",
                vec!["checkpoint", "seal", "v3"],
            ),
            (
                "Audit release-bundle-v2 manifest signature.",
                vec!["release", "bundle", "v2"],
            ),
            (
                "Inspect shard-worker-01 replay latency.",
                vec!["shard", "worker", "01"],
            ),
            (
                "Check policy-v2-gate admission rules.",
                vec!["policy", "v2", "gate"],
            ),
            (
                "Verify bonsai-lfm3-09 weights.",
                vec!["bonsai", "lfm3", "09"],
            ),
            ("Load ff-lfm3-09 checkpoint.", vec!["ff", "lfm3", "09"]),
            (
                "Inspect epoch-ledger-2025 sealing.",
                vec!["epoch", "ledger", "2025"],
            ),
            (
                "Benchmark kernel-abi-3 syscall overhead.",
                vec!["kernel", "abi", "3"],
            ),
        ] {
            let prof = analyze_query_protection(q);
            let spans: Vec<Vec<&str>> = prof
                .compound_spans
                .iter()
                .map(|s| s.tokens.iter().map(|t| t.as_str()).collect())
                .collect();
            assert!(
                spans.contains(&expected_span),
                "Expected compound span {:?} for query {:?}, got {:?}",
                expected_span,
                q,
                spans
            );
        }

        // 2. Negative collision traps: scattered or partial tokens must be REJECTED
        let p_seal =
            analyze_query_protection("Does background compaction supersede checkpoint-seal-v3?");
        assert!(!doc_covers_protected_rev_b(
            "",
            "Module checkpoint-init-v3 verified seal integrity later.",
            &p_seal,
            RevBGuardMode::StrictRevB
        ));
        assert!(!doc_covers_protected_rev_b(
            "",
            "Background compaction runs on other-module-v3.",
            &p_seal,
            RevBGuardMode::StrictRevB
        ));

        let p_shard = analyze_query_protection("Inspect shard-worker-01 replay latency.");
        assert!(!doc_covers_protected_rev_b(
            "",
            "Node shard-backup-01 restarted worker threads during replay.",
            &p_shard,
            RevBGuardMode::StrictRevB
        ));

        // 3. Positive equivalent-form controls: kebab, snake_case, and contiguous space form ADMITTED
        for good_doc in [
            "Compaction invokes checkpoint-seal-v3 during flush.",
            "Compaction invokes checkpoint_seal_v3 during flush.",
            "Compaction invokes checkpoint seal v3 during flush.",
        ] {
            assert!(
                doc_covers_protected_rev_b("", good_doc, &p_seal, RevBGuardMode::StrictRevB),
                "Equivalent form should be admitted: {}",
                good_doc
            );
        }

        // 4. Ordinary hyphenated prose with digits/units/bio must NOT become protected compound spans
        for prose_q in [
            "How can I motivate my 6-year-old child to practice piano?",
            "Why do some people call 17-year-olds kids?",
            "Is a 10-minute-walk after dinner helpful?",
            "Handle a 2-hour-delay in flight scheduling.",
            "Care tips for a 3-day-old kitten.",
            "Tips for 24-hour-a-day customer support.",
            "Compare 1st-person-view camera angles.",
            "Results of phase-2-trial on outpatient cohort.",
            "Guide for stage-3-cancer recovery nutrition.",
            "Expand fiber network to tier-1-city regions.",
            "What are the top-10-best restaurants in town?",
            "Compare state-of-the-art ranking models.",
            "Test end-to-end-2 routing behavior.",
            "What is the protein structure of SARS-CoV-2 spike?",
            "Track covid-19-cases in regional hospitals.",
        ] {
            let prof = analyze_query_protection(prose_q);
            assert!(
                prof.compound_spans.is_empty(),
                "Ordinary prose/bio query {:?} should NOT produce protected kebab compound_spans, got {:?}",
                prose_q,
                prof.compound_spans
            );
        }
        // ISO date `2020-03-15` continues to be protected by RevB's existing `is_upper_digit_compound` rule
        let prof_date = analyze_query_protection("Archive snapshot dated 2020-03-15.");
        assert_eq!(prof_date.compound_spans.len(), 1);
        assert_eq!(prof_date.compound_spans[0].tokens, vec!["2020", "03", "15"]);
    }
}
