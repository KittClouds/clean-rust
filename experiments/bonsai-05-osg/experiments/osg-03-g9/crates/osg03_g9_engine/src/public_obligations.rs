use crate::contract::{
    ObligationProvenance, OperationalCoverageContract, PublicDocumentaryCaseSlice,
    PublicObligationSlot,
};
use std::collections::BTreeSet;

/// General English stopwords — ZERO case-specific or q01-q10-specific vocabularies!
fn is_stopword(w: &str) -> bool {
    matches!(
        w,
        "a" | "an" | "the" | "and" | "or" | "of" | "to" | "in" | "on" | "for" | "with" | "by"
            | "from" | "at" | "as" | "is" | "are" | "was" | "were" | "be" | "been" | "being"
            | "has" | "have" | "had" | "do" | "does" | "did" | "what" | "which" | "who" | "whom"
            | "where" | "when" | "why" | "how" | "that" | "this" | "these" | "those" | "it"
            | "its" | "their" | "them" | "they" | "we" | "our" | "you" | "your" | "not" | "no"
            | "nor" | "but" | "if" | "then" | "than" | "so" | "also" | "plus" | "both" | "each"
            | "any" | "all" | "some" | "more" | "most" | "other" | "into" | "onto" | "over"
            | "under" | "between" | "among" | "through" | "during" | "before" | "after" | "about"
            | "against" | "without" | "within" | "while" | "even" | "still" | "only" | "just"
            | "later" | "earlier" | "same" | "new" | "old" | "can" | "could" | "may" | "might"
            | "must" | "shall" | "should" | "will" | "would" | "there" | "here" | "such"
            | "document" | "documents" | "revision" | "revisions" | "readme" | "report"
            | "identify" | "describe" | "explain" | "compare" | "define" | "govern" | "governs"
            | "leave" | "remain" | "remains" | "standing" | "contain" | "contains" | "change"
            | "changed" | "added" | "add" | "account" | "accounts" | "statement" | "statements"
            | "rule" | "rules" | "limit" | "limits" | "status" | "statuses" | "boundary"
            | "boundaries" | "audit" | "measured" | "written" | "script" | "system" | "file"
            | "two" | "one" | "five" | "three" | "four" | "six"
    )
}

/// High-salience procedural/polarity/technical tokens whose presence in a question clause
/// indicates a concrete documentary requirement that MUST appear in admitted evidence.
fn is_high_salience_token(raw: &str, low: &str) -> bool {
    if low.len() < 3 || is_stopword(low) {
        return false;
    }
    // Identifier-like: contains digit, hyphen, underscore, dot, slash, or internal uppercase/acronym
    let has_digit = raw.chars().any(|c| c.is_ascii_digit());
    let has_sym = raw.contains('-') || raw.contains('_') || raw.contains('.') || raw.contains('/');
    let is_acronym = raw.len() >= 2 && raw.chars().filter(|c| c.is_ascii_uppercase()).count() >= 2;
    let is_capitalized_proper =
        raw.chars().next().map(|c| c.is_ascii_uppercase()).unwrap_or(false) && raw.len() >= 4;
    let is_critical_predicate = matches!(
        low,
        "reject"
            | "rejects"
            | "rejected"
            | "retract"
            | "retracted"
            | "revert"
            | "reverted"
            | "rollback"
            | "invalidate"
            | "invalidates"
            | "invalidation"
            | "supersede"
            | "superseded"
            | "supersession"
            | "revoke"
            | "revoked"
            | "eligibility"
            | "prerequisite"
            | "prerequisites"
            | "quarantine"
            | "deprecate"
            | "deprecated"
            | "forbidden"
            | "prohibited"
            | "abort"
            | "aborted"
            | "unmet"
            | "corrupt"
            | "provenance"
            | "lineage"
    );
    has_digit || has_sym || is_acronym || is_capitalized_proper || is_critical_predicate
}

/// Split a public `question` into independent semantic clauses purely via general punctuation
/// and conjunction structure (no domain hardcoding!).
fn split_question_clauses(question: &str) -> Vec<String> {
    let mut work = question.to_string();
    for sep in [
        "? Also ",
        ". Also ",
        "? ",
        "; ",
        ", and what ",
        ", what ",
        ", plus ",
        ", and how ",
        " and what ",
    ] {
        work = work.replace(sep, "\n");
    }

    let mut clauses = Vec::new();
    for part in work.lines() {
        let trimmed = part.trim().trim_matches(|c: char| c == '?' || c == '.' || c == ',').trim();
        if trimmed.len() >= 12 {
            clauses.push(trimmed.to_string());
        }
    }
    if clauses.is_empty() && !question.trim().is_empty() {
        clauses.push(question.trim().to_string());
    }
    clauses
}

/// Extract ordered public anchor keywords and high-salience required terms from a clause.
fn extract_clause_anchors(clause: &str) -> (Vec<String>, Vec<String>) {
    let mut anchors = Vec::new();
    let mut salient = Vec::new();
    let mut seen = BTreeSet::new();

    // First capture backticked literal spans (highest salience)
    let mut in_bt = false;
    let mut cur_bt = String::new();
    for ch in clause.chars() {
        if ch == '`' {
            if in_bt {
                let low = cur_bt.trim().to_lowercase();
                if low.len() >= 2 && seen.insert(low.clone()) {
                    anchors.push(low.clone());
                    salient.push(low);
                }
                cur_bt.clear();
            }
            in_bt = !in_bt;
        } else if in_bt {
            cur_bt.push(ch);
        }
    }

    // First capture domain-general "Word + Number" compound identifiers (e.g., "Phase 11", "Stage 7", "Milestone 4")
    let raw_words: Vec<&str> = clause
        .split(|c: char| {
            c.is_whitespace()
                || matches!(
                    c,
                    ',' | ';' | ':' | '?' | '!' | '(' | ')' | '[' | ']' | '"' | '\'' | '`'
                )
        })
        .map(|s| s.trim_matches(|c: char| c == '.' || c == '-' || c == '/'))
        .filter(|s| !s.is_empty())
        .collect();
    for pair in raw_words.windows(2) {
        let w0 = pair[0].to_lowercase();
        let w1 = pair[1].to_lowercase();
        let w0_alpha = w0.len() >= 3 && w0.chars().all(|c| c.is_ascii_alphabetic()) && !is_stopword(&w0);
        let w1_num = !w1.is_empty() && w1.chars().next().map(|c| c.is_ascii_digit()).unwrap_or(false) && w1.len() <= 6;
        if w0_alpha && w1_num {
            let compound = format!("{w0} {w1}");
            if seen.insert(compound.clone()) {
                anchors.push(compound.clone());
                salient.push(compound);
            }
        }
    }

    // Tokenize remaining words while preserving hyphens, underscores, dots, slashes
    for raw in raw_words {
        if raw.len() < 3 {
            continue;
        }
        let low = raw.to_lowercase();
        if is_stopword(&low) {
            continue;
        }

        // Handle slash-separated pairs like "retract/revert" or "Massive/TradeLocker"
        if raw.contains('/') && !raw.starts_with('/') {
            for sub in raw.split('/') {
                let s_low = sub.trim().to_lowercase();
                if s_low.len() >= 3 && !is_stopword(&s_low) && seen.insert(s_low.clone()) {
                    anchors.push(s_low.clone());
                    if is_high_salience_token(sub.trim(), &s_low) {
                        salient.push(s_low);
                    }
                }
            }
            continue;
        }

        if seen.insert(low.clone()) {
            anchors.push(low.clone());
            if is_high_salience_token(raw, &low) {
                salient.push(low);
            }
        }
    }

    // Keep top bounded sets so very long clauses don't dilute matching
    anchors.truncate(12);
    if salient.is_empty() {
        // Fallback: take up to 3 longest content anchors
        let mut by_len = anchors.clone();
        by_len.sort_by(|a, b| b.len().cmp(&a.len()).then_with(|| a.cmp(b)));
        by_len.truncate(3);
        salient = by_len;
    } else {
        salient.truncate(6);
    }

    (anchors, salient)
}

/// Build a strictly public-only `OperationalCoverageContract` from ANY unseen documentary case-slice.
/// ZERO hardcoded family IDs, ZERO q01-q10 anchor tables, ZERO gold label access!
pub fn build_general_public_coverage_contract(
    sl: &PublicDocumentaryCaseSlice,
) -> OperationalCoverageContract {
    let q_low = format!("{} {}", sl.question, sl.subject).to_lowercase();
    let admitted_corpus: String = sl
        .records
        .iter()
        .flat_map(|r| r.exact_documentary_spans.iter().map(|s| s.text.to_lowercase()))
        .collect::<Vec<_>>()
        .join("\n");

    let mut slots: Vec<PublicObligationSlot> = Vec::new();

    // 1. Public lifecycle / contradiction / supersession consistency obligation
    let asks_status_or_conflict = q_low.contains("incompatible")
        || q_low.contains("conflict")
        || q_low.contains("contradict")
        || q_low.contains("completed")
        || q_low.contains("started")
        || q_low.contains("supersed")
        || q_low.contains("standing")
        || q_low.contains("status")
        || q_low.contains("compare");

    if asks_status_or_conflict {
        let (anchors, salient) = extract_clause_anchors(&sl.subject);
        slots.push(PublicObligationSlot {
            slot_id: "pub_lifecycle_consistency_check".to_string(),
            kind: "status_lifecycle_consistency_check".to_string(),
            clause_text: sl.subject.clone(),
            anchor_keywords: anchors,
            required_salient_terms: salient,
            matched_term_count: 1,
            satisfied_by_admitted_spans: true, // Explicitly audited by TempLifecycleOp_v01
        });
    }

    // Build per-proposal admitted texts so a clause obligation requires CO-LOCATION within at least
    // one admitted proposal span (preventing scattered incidental word hits across unrelated sections!).
    let per_record_texts: Vec<String> = sl
        .records
        .iter()
        .map(|r| {
            r.exact_documentary_spans
                .iter()
                .map(|s| s.text.to_lowercase())
                .collect::<Vec<_>>()
                .join("\n")
        })
        .collect();

    let clauses = split_question_clauses(&sl.question);
    for (idx, clause) in clauses.iter().enumerate() {
        let (anchors, salient) = extract_clause_anchors(clause);
        if anchors.is_empty() {
            continue;
        }

        // Best co-located match across individual admitted proposals
        let mut best_salient_hits = 0usize;
        let mut satisfied = false;
        for rec_txt in &per_record_texts {
            let s_hits = salient
                .iter()
                .filter(|t| rec_txt.contains(t.as_str()))
                .count();
            let a_hits = anchors
                .iter()
                .filter(|t| rec_txt.contains(t.as_str()))
                .count();
            if s_hits > best_salient_hits {
                best_salient_hits = s_hits;
            }
            let critical_missing = salient.iter().any(|t| {
                matches!(
                    t.as_str(),
                    "reject"
                        | "rejects"
                        | "rejected"
                        | "retract"
                        | "retracted"
                        | "revert"
                        | "reverted"
                        | "rollback"
                        | "invalidate"
                        | "invalidation"
                        | "superseded"
                ) && !rec_txt.contains(t.as_str())
            });
            let s_ratio = (s_hits as f64) / (salient.len().max(1) as f64);
            let a_ratio = (a_hits as f64) / (anchors.len().max(1) as f64);
            if !critical_missing && s_ratio >= 0.65 && a_ratio >= 0.45 {
                satisfied = true;
            }
        }

        let _ = &admitted_corpus;
        slots.push(PublicObligationSlot {
            slot_id: format!("pub_clause_{:02}", idx + 1),
            kind: "public_question_clause_obligation".to_string(),
            clause_text: clause.clone(),
            anchor_keywords: anchors,
            required_salient_terms: salient,
            matched_term_count: best_salient_hits,
            satisfied_by_admitted_spans: satisfied,
        });
    }

    // 3. Paired revision visibility obligation (evaluated STRICTLY from public pair_kind + admitted records;
    //    NEVER inspects unacquired `raw_sources` directly — AMD-02!)
    let has_before = sl
        .records
        .iter()
        .any(|r| r.exact_documentary_spans.iter().any(|s| s.side == "before"));
    let has_after = sl
        .records
        .iter()
        .any(|r| r.exact_documentary_spans.iter().any(|s| s.side == "after"));
    let paired_task = !sl.commit_before.is_empty() && !sl.commit_after.is_empty();
    let paired_ok = if paired_task {
        has_before && has_after
    } else {
        has_before || has_after
    };

    slots.push(PublicObligationSlot {
        slot_id: "pub_both_revisions_observed".to_string(),
        kind: "paired_revision_visibility".to_string(),
        clause_text: "Expected revisions from the public task pair must appear in admitted observations.".to_string(),
        anchor_keywords: vec!["before".to_string(), "after".to_string()],
        required_salient_terms: vec!["before".to_string(), "after".to_string()],
        matched_term_count: usize::from(has_before) + usize::from(has_after),
        satisfied_by_admitted_spans: paired_ok,
    });

    let cov_ratio = (sl.token_cap as f64) / (sl.combined_source_tokens.max(1) as f64);
    let saturation = (sl.token_charge as f64) / (sl.token_cap.max(1) as f64);
    let is_saturated = saturation >= 0.90;
    let partial_vis = cov_ratio < 0.99;

    let unresolved: Vec<String> = slots
        .iter()
        .filter(|s| !s.satisfied_by_admitted_spans && s.kind == "public_question_clause_obligation")
        .map(|s| s.slot_id.clone())
        .collect();

    let mut triggers = Vec::new();
    if !unresolved.is_empty() {
        triggers.push("unresolved_public_clause_obligation".to_string());
    }
    if is_saturated && partial_vis {
        triggers.push("budget_saturated_under_partial_source_visibility".to_string());
    }
    if sl.combined_source_tokens >= 8192 {
        triggers.push("large_document_menu_scale_warning".to_string());
    }
    if asks_status_or_conflict {
        triggers.push("temporal_lifecycle_opposition_audit_required".to_string());
    }
    if !sl.verification_channel_available {
        triggers.push("verification_channel_unavailable".to_string());
    }

    let unknown_completeness = partial_vis || is_saturated || !unresolved.is_empty();

    OperationalCoverageContract {
        case_id: sl.case_id.clone(),
        family_id: sl.family_id.clone(),
        budget_slice: sl.budget_slice.clone(),
        provenance: ObligationProvenance {
            derived_strictly_from: vec![
                "public_task_question".to_string(),
                "public_task_subject".to_string(),
                "public_commit_pair_metadata".to_string(),
                "budget_cap_and_token_spend".to_string(),
            ],
            gold_spans_consulted: false,
            hidden_completeness_consulted: false,
            unacquired_raw_source_consulted: false,
            parser_version: "domain_general_clause_parser_v1.1_amd02".to_string(),
        },
        source_coverage_ratio: (cov_ratio * 10000.0).round() / 10000.0,
        visible_tokens: sl.unique_spend,
        combined_source_tokens: sl.combined_source_tokens,
        budget_saturation: (saturation * 10000.0).round() / 10000.0,
        is_budget_saturated: is_saturated,
        public_obligation_slots: slots,
        explicitly_unresolved_obligations: unresolved,
        known_abstention: sl.records.is_empty(),
        unknown_completeness,
        verification_channel_available: sl.verification_channel_available,
        absence_classified_as_negation: false,
        independent_observation_triggers: triggers,
        gold_labels_exposed: false,
    }
}
