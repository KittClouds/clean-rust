//! Clause-level discourse attribution, quoted-refutation filtering, alias & concept extraction,
//! and general precondition parsing (`key=value`).

use fabrique_runtime_00::compiler::{compile_negation_and_modality, split_sentences};

use crate::schema::{Passage, Query};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Precondition {
    pub key: String,
    pub value: String,
}

#[derive(Clone, Debug)]
pub struct DiscourseAnalysis {
    pub asserted_clauses: Vec<String>,
    pub refuted_or_quoted_clauses: Vec<String>,
    pub is_unratified_or_draft: bool,
    pub is_partial_pending: bool,
    pub is_revocation_bulletin: bool,
    pub is_retroactive_correction: bool,
    pub is_negative_ruling: bool,
    pub is_affirmative_ruling: bool,
    pub is_cutover_notice: bool,
    pub is_superseded_or_expired: bool,
    pub aliases: Vec<(String, String)>, // (primary_entity, alias_entity)
    pub preconditions: Vec<Precondition>,
    pub concept_ngrams: Vec<String>,
}

#[derive(Clone, Debug)]
pub struct CompiledQueryV2 {
    pub raw: String,
    pub normalized: String,
    pub is_negated: bool,
    pub is_passive: bool,
    pub target_subj: Option<String>,
    pub target_obj: Option<String>,
    pub entities: Vec<String>,
    pub relation_stems: Vec<String>,
    pub domain_tokens: Vec<String>,
}

pub fn extract_coded_entities(text: &str) -> Vec<String> {
    let mut out = Vec::new();
    for raw in text.split(|c: char| {
        c.is_whitespace() || matches!(c, ',' | ';' | '(' | ')' | '[' | ']' | '?' | '!' | '"' | '\'')
    }) {
        let tok = raw.trim_matches(|c: char| matches!(c, '.' | ':' | '/'));
        if tok.len() < 4 {
            continue;
        }
        let has_hd = tok.contains('-') || tok.chars().any(|c| c.is_ascii_digit());
        let starts_upper = tok.chars().next().is_some_and(|c| c.is_ascii_uppercase());
        if starts_upper && has_hd && !out.iter().any(|x| x == tok) {
            out.push(tok.to_string());
        }
    }
    out
}

pub fn contains_whole_token_cs(haystack: &str, tok: &str) -> bool {
    let hb = haystack.as_bytes();
    let tb = tok.as_bytes();
    if tb.is_empty() || hb.len() < tb.len() {
        return false;
    }
    let mut i = 0;
    while i + tb.len() <= hb.len() {
        if &hb[i..i + tb.len()] == tb {
            let l_ok = i == 0 || !(hb[i - 1].is_ascii_alphanumeric() || hb[i - 1] == b'-');
            let r_ok = i + tb.len() == hb.len()
                || !(hb[i + tb.len()].is_ascii_alphanumeric() || hb[i + tb.len()] == b'-');
            if l_ok && r_ok {
                return true;
            }
        }
        i += 1;
    }
    false
}

pub fn compile_query_v2(q: &Query) -> CompiledQueryV2 {
    let ff = compile_negation_and_modality(&q.text);
    let lower = q.text.to_lowercase();
    let mut is_neg = ff.operator_id == "NOT";
    for cue in [
        "falsified",
        "repudiate",
        "refrain from",
        "disproven",
        "false that",
        "rejected that",
        "deny that",
        " not ",
    ] {
        if lower.contains(cue) {
            is_neg = true;
            break;
        }
    }
    let is_passive = lower.contains(" is ") && lower.contains(" by ");
    let mut entities = extract_coded_entities(&q.text);
    if let Some(h) = &q.hints.entity {
        if !entities.contains(h) {
            entities.insert(0, h.clone());
        }
    }
    let (target_subj, target_obj) = if entities.len() >= 2 {
        if is_passive {
            (Some(entities[1].clone()), Some(entities[0].clone()))
        } else {
            (Some(entities[0].clone()), Some(entities[1].clone()))
        }
    } else {
        (entities.first().cloned().or_else(|| q.hints.entity.clone()), None)
    };

    let stop = [
        "what", "which", "does", "currently", "under", "from", "with", "that", "whether",
        "when", "how", "did", "the", "for", "and", "are", "was", "were", "hold", "holds",
        "holding", "applies", "apply", "rule", "rules", "policy", "directive", "ruling",
        "decision", "authoritative", "binding", "enacted", "governs", "govern", "official",
        "officially", "falsified", "disproven", "false", "true", "deny", "repudiate",
        "refrain", "not", "into", "across", "combining", "active", "sources", "agree",
        "membership", "cohort", "tier", "failover", "target", "transition", "occur",
        "continuously", "all", "intervals", "each", "phase", "take", "effect", "change",
        "validly", "placement", "allocation",
    ];
    let mut relation_stems = Vec::new();
    let mut domain_tokens = Vec::new();
    for tok in ff
        .normalized_question
        .split(|c: char| !c.is_alphanumeric())
        .filter(|s| s.len() >= 4)
    {
        let lt = tok.to_lowercase();
        if entities.iter().any(|e| e.to_lowercase().contains(&lt)) {
            continue;
        }
        if !stop.contains(&lt.as_str()) {
            if !domain_tokens.contains(&lt) {
                domain_tokens.push(lt.clone());
            }
            let stem = lt
                .trim_end_matches("ing")
                .trim_end_matches("ed")
                .trim_end_matches('s')
                .to_string();
            if stem.len() >= 3 && !relation_stems.contains(&stem) {
                relation_stems.push(stem);
            }
        }
    }

    CompiledQueryV2 {
        raw: q.text.clone(),
        normalized: ff.normalized_question,
        is_negated: is_neg,
        is_passive,
        target_subj,
        target_obj,
        entities,
        relation_stems,
        domain_tokens,
    }
}

/// Strips double/single-quoted refutation blocks and flags refutation clauses so quoted false
/// claims inside `/ledger/` refutation records are never mistaken for positive assertions.
fn split_quoted_and_refuted_clauses(sentence: &str, asserted: &mut Vec<String>, refuted: &mut Vec<String>) {
    let lower = sentence.to_lowercase();
    let has_refute_frame = lower.contains("rejected assertion")
        || lower.contains("formally disproved")
        || lower.contains("declined to enact")
        || lower.contains("critics claimed")
        || lower.contains("quoted claim was refuted")
        || lower.contains("proposed effective date")
        || lower.contains("pending ratification")
        || lower.contains("awaiting ratification")
        || lower.contains("awaiting quorum");

    if has_refute_frame || sentence.contains('"') {
        // Extract quoted segments explicitly into `refuted`
        let mut rest = String::with_capacity(sentence.len());
        let mut in_quote = false;
        let mut cur_q = String::new();
        for ch in sentence.chars() {
            if ch == '"' {
                if in_quote {
                    if !cur_q.trim().is_empty() {
                        refuted.push(cur_q.trim().to_string());
                    }
                    cur_q.clear();
                    in_quote = false;
                } else {
                    in_quote = true;
                }
            } else if in_quote {
                cur_q.push(ch);
            } else {
                rest.push(ch);
            }
        }
        if has_refute_frame {
            refuted.push(rest);
        } else if !rest.trim().is_empty() {
            asserted.push(rest);
        }
    } else {
        asserted.push(sentence.to_string());
    }
}

pub fn extract_preconditions(text: &str) -> Vec<Precondition> {
    let mut out = Vec::new();
    for raw in text.split(|c: char| c.is_whitespace() || matches!(c, ',' | ';' | '.' | '(' | ')' | '[' | ']')) {
        if let Some((k, v)) = raw.split_once('=') {
            let k_clean = k.trim().to_lowercase();
            let v_clean = v.trim().to_lowercase();
            if !k_clean.is_empty()
                && !v_clean.is_empty()
                && k_clean.chars().all(|c| c.is_ascii_alphanumeric() || c == '_')
                && v_clean
                    .chars()
                    .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
                && !out.iter().any(|p: &Precondition| p.key == k_clean && p.value == v_clean)
            {
                out.push(Precondition {
                    key: k_clean,
                    value: v_clean,
                });
            }
        }
    }
    out
}

pub fn extract_aliases(text: &str) -> Vec<(String, String)> {
    let mut out = Vec::new();
    let markers = [
        "formerly designated ",
        "previously tracked as ",
        "previously known as ",
        "renamed from ",
        "formerly ",
        "codename ",
    ];
    for line in text.lines() {
        let lt = line.trim();
        if lt.is_empty() || lt.starts_with('[') {
            continue;
        }
        let lower = lt.to_lowercase();
        let mut matched_starts: Vec<usize> = Vec::new();
        for m in markers {
            if let Some(idx) = lower.find(m) {
                if matched_starts.contains(&idx) {
                    continue;
                }
                let after = &lt[idx + m.len()..];
                let alias_tok = after
                    .split(|c: char| c.is_whitespace() || matches!(c, ')' | ',' | ';' | '.'))
                    .next()
                    .unwrap_or("")
                    .trim();
                let before = &lt[..idx];
                // Nearest coded entity before the parenthetical or marker
                let primary_tok = extract_coded_entities(before).into_iter().last();
                if let (Some(prim), false) = (primary_tok, alias_tok.is_empty()) {
                    if prim != alias_tok
                        && alias_tok.chars().next().is_some_and(|c| c.is_ascii_uppercase())
                        && !out.iter().any(|(p, a)| p == &prim && a == alias_tok)
                    {
                        matched_starts.push(idx);
                        out.push((prim, alias_tok.to_string()));
                    }
                }
            }
        }
    }
    out
}

fn extract_concept_ngrams(asserted_clauses: &[String]) -> Vec<String> {
    let stop = [
        "the", "and", "for", "that", "this", "with", "from", "into", "under", "during", "only",
        "prior", "rule", "mandate", "policy", "record", "schedule", "decree", "overhaul",
        "ratified", "effect", "replacing", "effective", "starting", "until", "belongs",
        "workloads", "inside", "routed", "strictly", "permanently", "without",
        "numeric", "assigned", "descriptive", "bridge", "governance", "minutes", "update",
        "enacted", "directive", "baseline", "dispatch", "allocation", "placement",
    ];
    let mut ngrams = Vec::new();
    for sent in asserted_clauses {
        for cl in sent.split([',', ';']) {
            let words: Vec<String> = cl
                .split(|c: char| !c.is_alphanumeric() && c != '-')
                .map(|w| w.trim_matches('-').to_lowercase())
                .filter(|w| {
                    w.len() >= 3
                        && !stop.contains(&w.as_str())
                        && !w.chars().all(|c| c.is_ascii_digit())
                        && !w.starts_with("org-")
                })
                .collect();
            for win in words.windows(3) {
                let g = format!("{} {} {}", win[0], win[1], win[2]);
                if !ngrams.contains(&g) {
                    ngrams.push(g);
                }
            }
        }
    }
    ngrams
}

pub fn analyze_discourse(p: &Passage) -> DiscourseAnalysis {
    let src = p.locator.source.to_lowercase();
    let lower = p.text.to_lowercase();

    let mut asserted_clauses = Vec::new();
    let mut refuted_or_quoted_clauses = Vec::new();
    for line in p.text.lines() {
        let lt = line.trim();
        if lt.is_empty() || lt.starts_with('[') {
            continue;
        }
        for sent in split_sentences(lt) {
            split_quoted_and_refuted_clauses(
                &sent,
                &mut asserted_clauses,
                &mut refuted_or_quoted_clauses,
            );
        }
    }

    let is_unratified_or_draft = src.contains("/chat/")
        || src.contains("/drafts/")
        || src.contains("/audit/")
        || src.contains("/logs/")
        || lower.contains("unratified")
        || lower.contains("draft suggestion")
        || lower.contains("chat speculation")
        || lower.contains("awaiting ratification")
        || lower.contains("pending ratification")
        || lower.contains("awaiting quorum")
        || lower.contains("not enacted")
        || lower.contains("proposed effective date only");

    let is_partial_pending = lower.contains("pending downstream tier mapping")
        || lower.contains("absent from snapshot")
        || lower.contains("partial record")
        || lower.contains("intermediate record missing")
        || lower.contains("gap between prior expiry");

    let is_revocation_bulletin = src.contains("/bulletins/")
        || lower.contains("emergency bulletin")
        || lower.contains("security bulletin")
        || lower.contains("nullifies ");

    let is_retroactive_correction = lower.contains("retroactive correction")
        || lower.contains("retroactively")
        || (src.contains("/corrections/") && lower.contains("amending"));

    let asserted_joined = asserted_clauses.join(" ").to_lowercase();
    let is_negative_ruling = asserted_joined.contains("denies")
        || asserted_joined.contains("prohibits")
        || asserted_joined.contains("explicitly denies")
        || asserted_joined.contains("request rejected")
        || asserted_joined.contains("explicit negative");

    let is_affirmative_ruling = !is_negative_ruling
        && !is_unratified_or_draft
        && (asserted_joined.contains("requires")
            || asserted_joined.contains("enforces")
            || asserted_joined.contains("mandate")
            || asserted_joined.contains("enacted")
            || asserted_joined.contains("binding"));

    let is_cutover_notice = !is_unratified_or_draft
        && (src.contains("/governance/minutes") || lower.contains("schedule decree") || lower.contains("ratification receipt"))
        && (lower.contains("effective") || lower.contains("terminates") || lower.contains("replacing prior"));

    let is_superseded_or_expired =
        lower.contains("superseded") || lower.contains("expired") || lower.contains("prior ");

    let aliases = extract_aliases(&p.text);
    let preconditions = extract_preconditions(&p.text);
    let concept_ngrams = extract_concept_ngrams(&asserted_clauses);

    DiscourseAnalysis {
        asserted_clauses,
        refuted_or_quoted_clauses,
        is_unratified_or_draft,
        is_partial_pending,
        is_revocation_bulletin,
        is_retroactive_correction,
        is_negative_ruling,
        is_affirmative_ruling,
        is_cutover_notice,
        is_superseded_or_expired,
        aliases,
        preconditions,
        concept_ngrams,
    }
}

#[derive(Clone, Copy, Debug)]
pub struct RoleAssessment {
    pub score: f64,
    pub aligned: bool,
    pub reversed: bool,
    pub bystander: bool,
    pub wrong_rel: bool,
}

/// Clause-scoped active/passive `(subj, obj)` role check.
/// Evaluates only non-quoted asserted clauses and splits at `,` / `;` so nested clauses
/// like `"although X inspected Z, Y is mandated by W"` never leak `X` into the passive predication!
pub fn assess_clause_scoped_role(
    cq: &CompiledQueryV2,
    da: &DiscourseAnalysis,
) -> RoleAssessment {
    let Some(subj) = cq.target_subj.as_deref() else {
        return RoleAssessment {
            score: 0.0,
            aligned: false,
            reversed: false,
            bystander: false,
            wrong_rel: false,
        };
    };
    let Some(obj) = cq.target_obj.as_deref() else {
        return RoleAssessment {
            score: 0.0,
            aligned: false,
            reversed: false,
            bystander: false,
            wrong_rel: false,
        };
    };

    let mut aligned = false;
    let mut reversed = false;
    let mut bystander = false;
    let mut best_rel = 0.0f64;

    for sent in &da.asserted_clauses {
        // Split into syntactic clauses so introductory subordinate clauses stay separate!
        for clause in sent.split([',', ';']) {
            let cl = clause.trim();
            if cl.is_empty() {
                continue;
            }
            let cl_low = cl.to_lowercase();
            if !cq.relation_stems.is_empty() {
                let hits = cq
                    .relation_stems
                    .iter()
                    .filter(|st| cl_low.contains(st.as_str()))
                    .count();
                best_rel = best_rel.max(hits as f64 / cq.relation_stems.len() as f64);
            } else {
                best_rel = 1.0;
            }

            if contains_whole_token_cs(cl, subj) && contains_whole_token_cs(cl, obj) {
                if let (Some(ps), Some(po)) = (cl.find(subj), cl.find(obj)) {
                    let (lo, hi) = if ps < po {
                        (ps + subj.len(), po)
                    } else {
                        (po + obj.len(), ps)
                    };
                    let mid = &cl[lo..hi];
                    let mid_low = mid.to_lowercase();
                    let is_pass = mid_low.contains(" by ")
                        && (mid_low.contains(" is ")
                            || mid_low.contains(" was ")
                            || mid_low.contains(" are "));
                    let mid_ents = extract_coded_entities(mid);
                    if !mid_ents.is_empty() || cl_low.contains("without direct intervention") {
                        bystander = true;
                    } else if ps < po {
                        if is_pass {
                            reversed = true;
                        } else {
                            aligned = true;
                        }
                    } else if is_pass {
                        aligned = true;
                    } else {
                        reversed = true;
                    }
                }
            }
        }
    }

    let wrong_rel = !aligned && best_rel < 0.30 && da.refuted_or_quoted_clauses.is_empty();
    let score = (if aligned { 2.4 } else { 0.0 })
        - (if reversed { 3.0 } else { 0.0 })
        - (if bystander { 2.8 } else { 0.0 })
        + 1.2 * best_rel
        - (if !da.refuted_or_quoted_clauses.is_empty() && !aligned {
            3.5
        } else {
            0.0
        });
    RoleAssessment {
        score,
        aligned,
        reversed,
        bystander,
        wrong_rel,
    }
}
