//! Typed Negation/Modality Compiler, Sentence Splitter, and Contiguous Span Builder.
//! Mirrors `ff-lfm3-09/common09.py` & `worlds_05.py` character-for-character.

use anyhow::{bail, Result};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CompiledQuestion {
    pub raw_question: String,
    pub normalized_question: String,
    pub operator_id: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BuiltPrompt {
    pub text: String,
    pub q_span: (usize, usize),
    pub inv_span: (usize, usize),
    pub clo_span: (usize, usize),
    pub cand_spans: Vec<(usize, usize)>,
    pub cand_sentences: Vec<String>,
    pub inv_sentence: String,
    pub clo_sentence: String,
}

#[inline]
fn is_word_char(c: char) -> bool {
    c.is_alphanumeric() || c == '_'
}

fn replace_word_bounded(text: &str, pat: &str, repl: &str, count_limit: usize) -> (String, bool) {
    let mut out = String::with_capacity(text.len() + 16);
    let mut i = 0;
    let mut replaced = 0usize;
    let bytes = text.as_bytes();
    while i < text.len() {
        if (count_limit == 0 || replaced < count_limit) && text[i..].starts_with(pat) {
            let left_ok = if i == 0 {
                true
            } else {
                text[..i].chars().next_back().is_none_or(|c| !is_word_char(c))
            };
            let after = i + pat.len();
            let right_ok = if after >= bytes.len() {
                true
            } else {
                text[after..].chars().next().is_none_or(|c| !is_word_char(c))
            };
            if left_ok && right_ok {
                out.push_str(repl);
                i = after;
                replaced += 1;
                continue;
            }
        }
        let ch = text[i..].chars().next().unwrap();
        out.push(ch);
        i += ch.len_utf8();
    }
    (out, replaced > 0)
}

/// Entity-agnostic grammatical negation & epistemic modal compiler.
pub fn compile_negation_and_modality(question_text: &str) -> CompiledQuestion {
    let mut q = question_text.trim().to_string();
    let mut is_neg = false;

    // 1. Clause-prefix negations
    if let Some(rest) = q.strip_prefix("Is it false that") {
        let trimmed = rest.trim_start();
        if trimmed.len() < rest.len() {
            q = format!("Is it true that {}", trimmed);
            is_neg = true;
        }
    } else if let Some(rest) = q.strip_prefix("Is it disproven") {
        if rest.is_empty() || rest.chars().next().is_none_or(|c| !is_word_char(c)) {
            q = format!("Is it shown{}", rest);
            is_neg = true;
        }
    } else {
        let (nq, hit) = replace_word_bounded(&q, "deny that", "show that", 1);
        if hit {
            q = nq;
            is_neg = true;
        }
    }

    // 2. Predicate-level explicit negation
    for (pat, repl) in [
        ("currently not hold", "currently hold"),
        ("does not hold", "holds"),
        ("do not hold", "hold"),
        ("is not holding", "is holding"),
        ("not hold", "hold"),
    ] {
        let (nq, hit) = replace_word_bounded(&q, pat, repl, 0);
        if hit {
            q = nq;
            is_neg = true;
        }
    }

    // 3. Epistemic modal 'whether' -> 'that'
    for verb in ["confirm", "verify", "establish", "show"] {
        let pat = format!("{} whether", verb);
        let repl = format!("{} that", verb);
        let (nq, _) = replace_word_bounded(&q, &pat, &repl, 0);
        q = nq;
    }

    CompiledQuestion {
        raw_question: question_text.to_string(),
        normalized_question: q,
        operator_id: if is_neg { "NOT" } else { "IDENTITY" }.to_string(),
    }
}

/// Exact match for `re.split(r"(?<=\.) ", text.strip())` (note single space after period).
pub fn split_sentences(text: &str) -> Vec<String> {
    let trimmed = text.trim();
    if trimmed.is_empty() {
        return Vec::new();
    }
    let mut parts = Vec::new();
    let mut start = 0usize;
    let bytes = trimmed.as_bytes();
    let mut i = 0usize;
    while i + 1 < bytes.len() {
        if bytes[i] == b'.' && bytes[i + 1] == b' ' {
            parts.push(trimmed[start..=i].to_string());
            start = i + 2;
            i += 2;
        } else {
            i += 1;
        }
    }
    if start < bytes.len() {
        parts.push(trimmed[start..].to_string());
    }
    parts
}

/// Pure ASCII punctuation/whitespace splitter matching Python `r05._word_spans` (`" ,.:;?"`).
/// Note: returns UTF-8 byte offsets within `text`, and assumes ASCII delimiters matching the prompt schema.
pub fn word_spans(text: &str, cs: usize, ce: usize) -> Vec<(usize, usize)> {
    let sub = &text[cs..ce];
    let mut out = Vec::new();
    let bytes = sub.as_bytes();
    let mut i = 0usize;
    while i < bytes.len() {
        while i < bytes.len() && matches!(bytes[i], b' ' | b',' | b'.' | b':' | b';' | b'?') {
            i += 1;
        }
        if i >= bytes.len() {
            break;
        }
        let mut j = i;
        while j < bytes.len() && !matches!(bytes[j], b' ' | b',' | b'.' | b':' | b';' | b'?') {
            j += 1;
        }
        out.push((cs + i, cs + j));
        i = j;
    }
    out
}

pub fn contiguous_span_indices(n_words: usize, max_span_words: usize) -> Vec<(usize, usize)> {
    let mut out = Vec::new();
    for i in 0..n_words {
        let end_lim = (i + max_span_words).min(n_words);
        for j in i..end_lim {
            out.push((i, j));
        }
    }
    out
}

pub fn span_text(text: &str, w_spans: &[(usize, usize)], pair: (usize, usize)) -> String {
    let mut parts = Vec::with_capacity(pair.1 - pair.0 + 1);
    for &(s, e) in w_spans.iter().take(pair.1 + 1).skip(pair.0) {
        parts.push(&text[s..e]);
    }
    parts.join(" ")
}

/// Construct E-first prompt & exact sentence character spans matching `w05.build_prompt_with_sentence_spans`.
pub fn build_prompt_with_sentence_spans(sel_obs: &str, norm_q: &str) -> Result<BuiltPrompt> {
    let sents = split_sentences(sel_obs);
    if sents.len() < 2 {
        bail!("Expected at least inventory + closure in: {:?}", sel_obs);
    }
    let n_cand = sents.len() - 2;
    let prefix = "Observation: ";
    let mut cur = prefix.len();
    let mut cand_spans = Vec::with_capacity(n_cand);
    let mut inv_span = (0, 0);
    let mut clo_span = (0, 0);
    for (idx, s) in sents.iter().enumerate() {
        let cs = cur;
        let ce = cur + s.len();
        if idx < n_cand {
            cand_spans.push((cs, ce));
        } else if idx == n_cand {
            inv_span = (cs, ce);
        } else {
            clo_span = (cs, ce);
        }
        cur = ce + 1;
    }
    let obs_joined = sents.join(" ");
    let q_prefix = format!("{}{}\nQuestion: ", prefix, obs_joined);
    let full_text = format!("{}{}\nAnswer:", q_prefix, norm_q);
    let q_span = (q_prefix.len(), q_prefix.len() + norm_q.len());
    Ok(BuiltPrompt {
        text: full_text,
        q_span,
        inv_span,
        clo_span,
        cand_spans,
        cand_sentences: sents[..n_cand].to_vec(),
        inv_sentence: sents[n_cand].clone(),
        clo_sentence: sents[n_cand + 1].clone(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_compiler_negation_and_modality() {
        let c1 = compile_negation_and_modality(
            "Do statutory filings audited by M1 verify whether S does not hold O?",
        );
        assert_eq!(c1.normalized_question, "Do statutory filings audited by M1 verify that S holds O?");
        assert_eq!(c1.operator_id, "NOT");

        let c2 = compile_negation_and_modality("Is it disproven by M1 that A holds B?");
        assert_eq!(c2.normalized_question, "Is it shown by M1 that A holds B?");
        assert_eq!(c2.operator_id, "NOT");

        let c3 = compile_negation_and_modality("Following inspection by M1 and M2, do records establish that S holds O?");
        assert_eq!(c3.normalized_question, "Following inspection by M1 and M2, do records establish that S holds O?");
        assert_eq!(c3.operator_id, "IDENTITY");
    }

    #[test]
    fn test_spans_and_prompt() {
        let bp = build_prompt_with_sentence_spans(
            "A holds B. Inventories cover: A, B. Unlisted items remain unverified.",
            "Does A hold B?",
        )
        .unwrap();
        assert_eq!(bp.cand_spans.len(), 1);
        let qws = word_spans(&bp.text, bp.q_span.0, bp.q_span.1);
        assert_eq!(qws.len(), 4);
        assert_eq!(&bp.text[qws[1].0..qws[1].1], "A");
        assert_eq!(&bp.text[qws[3].0..qws[3].1], "B");
    }
}
