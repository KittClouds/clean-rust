//! Stage B: Sentence-boundary geometry investigation comparing `V02Ascii` (`2,204`
//! sentences on `docs/shortrun.md`) vs `UnicodeClosingQuotes` vs the pinned R05
//! `.structural.pnss` count (`2,361`), plus downstream impact on `F06_boundaries_quotes`
//! candidate reachability and masked `C3` sentence purity.

use std::collections::BTreeSet;

use crate::candidates::{build_native_proposer, extract_native_candidates};
use crate::corpus_synth::{Population, SeedBudget, Split};
use crate::json::Json;
use crate::token::{sentence_ranges_with_policy, tokenize_with_policy, SentencePolicy, Vocab};

#[derive(Clone, Debug)]
pub struct PolicySummary {
    pub policy: &'static str,
    pub shortrun_sentences: usize,
    pub shortrun_tokens: usize,
    pub eval_total_sentences: usize,
    pub f06_eval_mentions: usize,
    pub f06_native_accessible: usize,
    pub f06_exact_token_aligned: usize,
}

#[derive(Clone, Debug)]
pub struct SentenceGeometryReport {
    pub v02: PolicySummary,
    pub unicode_quotes: PolicySummary,
    pub r05_shortrun_sentences: usize,
    pub shared_end_offsets_v02_vs_unicode: usize,
    pub v02_only_ends: usize,
    pub unicode_only_ends: usize,
    pub sample_curly_quote_deltas: Vec<String>,
}

pub fn run_sentence_geometry_audit(
    shortrun_text: &str,
    pop: &Population,
    budget: SeedBudget,
) -> SentenceGeometryReport {
    let r_v02 = sentence_ranges_with_policy(shortrun_text, SentencePolicy::V02Ascii);
    let r_uni = sentence_ranges_with_policy(shortrun_text, SentencePolicy::UnicodeClosingQuotes);
    let mut v1 = Vocab::from_tokens(Vec::new());
    let (tok_v02, _) = tokenize_with_policy(shortrun_text, &mut v1, SentencePolicy::V02Ascii);
    let mut v2 = Vocab::from_tokens(Vec::new());
    let (tok_uni, _) =
        tokenize_with_policy(shortrun_text, &mut v2, SentencePolicy::UnicodeClosingQuotes);

    let set_v02: BTreeSet<u32> = r_v02.iter().map(|&(_, e)| e).collect();
    let set_uni: BTreeSet<u32> = r_uni.iter().map(|&(_, e)| e).collect();
    let shared = set_v02.intersection(&set_uni).count();
    let v02_only = set_v02.difference(&set_uni).count();
    let uni_only_vec: Vec<u32> = set_uni.difference(&set_v02).copied().collect();

    let mut samples = Vec::new();
    for &end in uni_only_vec.iter().take(6) {
        let lo = end.saturating_sub(48) as usize;
        let hi = (end as usize + 24).min(shortrun_text.len());
        let mut s = lo;
        while s > 0 && !shortrun_text.is_char_boundary(s) {
            s -= 1;
        }
        let mut e = hi;
        while e < shortrun_text.len() && !shortrun_text.is_char_boundary(e) {
            e += 1;
        }
        if let Some(snippet) = shortrun_text.get(s..e) {
            samples.push(snippet.replace('\n', "\\n"));
        }
    }

    let sum_v02 = eval_policy_on_pop(
        pop,
        budget,
        SentencePolicy::V02Ascii,
        r_v02.len(),
        tok_v02.len(),
    );
    let sum_uni = eval_policy_on_pop(
        pop,
        budget,
        SentencePolicy::UnicodeClosingQuotes,
        r_uni.len(),
        tok_uni.len(),
    );

    SentenceGeometryReport {
        v02: sum_v02,
        unicode_quotes: sum_uni,
        r05_shortrun_sentences: 2_361,
        shared_end_offsets_v02_vs_unicode: shared,
        v02_only_ends: v02_only,
        unicode_only_ends: uni_only_vec.len(),
        sample_curly_quote_deltas: samples,
    }
}

fn eval_policy_on_pop(
    pop: &Population,
    budget: SeedBudget,
    policy: SentencePolicy,
    shortrun_sentences: usize,
    shortrun_tokens: usize,
) -> PolicySummary {
    let proposer = build_native_proposer(pop, budget, policy);
    let mut eval_total_sentences = 0usize;
    let mut f06_eval_mentions = 0usize;
    let mut f06_native_accessible = 0usize;
    let mut f06_exact_token_aligned = 0usize;

    for doc in &pop.docs {
        if doc.split != Split::Eval {
            continue;
        }
        let (toks, sents, cands) = extract_native_candidates(&proposer, &doc.text, policy);
        eval_total_sentences += sents.len();
        if doc.family == "F06_boundaries_quotes" {
            for m in &doc.mentions {
                f06_eval_mentions += 1;
                if cands
                    .iter()
                    .any(|c| c.start_byte == m.start_byte && c.end_byte == m.end_byte)
                {
                    f06_native_accessible += 1;
                }
                if toks.iter().any(|t| t.start_byte == m.start_byte)
                    && toks.iter().any(|t| t.end_byte == m.end_byte)
                {
                    f06_exact_token_aligned += 1;
                }
            }
        }
    }

    PolicySummary {
        policy: policy.as_str(),
        shortrun_sentences,
        shortrun_tokens,
        eval_total_sentences,
        f06_eval_mentions,
        f06_native_accessible,
        f06_exact_token_aligned,
    }
}

pub fn report_to_json(r: &SentenceGeometryReport) -> Json {
    Json::obj()
        .put("contract", "dv00a2.sentence-geometry/v1")
        .put("r05_shortrun_sentences", r.r05_shortrun_sentences)
        .put("v02_policy", policy_json(&r.v02))
        .put(
            "unicode_closing_quotes_policy",
            policy_json(&r.unicode_quotes),
        )
        .put(
            "shared_end_offsets_v02_vs_unicode",
            r.shared_end_offsets_v02_vs_unicode,
        )
        .put("v02_only_ends", r.v02_only_ends)
        .put("unicode_only_ends", r.unicode_only_ends)
        .put(
            "sample_curly_quote_deltas",
            Json::Arr(
                r.sample_curly_quote_deltas
                    .iter()
                    .map(|s| Json::Str(s.clone()))
                    .collect(),
            ),
        )
}

fn policy_json(p: &PolicySummary) -> Json {
    Json::obj()
        .put("policy", p.policy)
        .put("shortrun_sentences", p.shortrun_sentences)
        .put("shortrun_tokens", p.shortrun_tokens)
        .put("eval_total_sentences", p.eval_total_sentences)
        .put("f06_eval_mentions", p.f06_eval_mentions)
        .put("f06_native_accessible", p.f06_native_accessible)
        .put("f06_exact_token_aligned", p.f06_exact_token_aligned)
}
