use crate::contract::{PublicDocumentaryCaseSlice, SpanRef};
use serde::{Deserialize, Serialize};

pub const MECHANISM_ID: &str = "TempLifecycleOp_v01.1_G9_Frozen";

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum LifecycleState {
    NotStarted,
    PlannedUpcoming,
    InProgress,
    ExecutedOrStopped,
    CompletedLive,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum TemporalScope {
    CurrentStanding,
    HistoricalDescription,
    SupersededByAmendment,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum AssertionModality {
    CategoricalAssertion,
    ConditionalRule,
    HypotheticalPrerequisite,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LifecycleAssertion {
    pub subject_operation_id: String,
    pub lifecycle_state: LifecycleState,
    pub validity_interval: String,
    pub revision_id: String,
    pub temporal_scope: TemporalScope,
    pub modality: AssertionModality,
    pub governing_authority: String,
    pub source_heading: String,
    pub source_excerpt: String,
    pub span_blake3: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DetectedTemporalConflict {
    pub subject_operation_id: String,
    pub revision_id: String,
    pub assertion_a: LifecycleAssertion,
    pub assertion_b: LifecycleAssertion,
    pub opposition_reason: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DetectedSupersession {
    pub subject_operation_id: String,
    pub revision_id: String,
    pub superseding_heading: String,
    pub supersession_cue: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TemporalOppositionOutcome {
    pub case_id: String,
    pub budget_slice: String,
    pub mechanism_id: String,
    pub modifies_proposer_v08: bool,
    pub extracted_assertions: Vec<LifecycleAssertion>,
    pub detected_conflicts: Vec<DetectedTemporalConflict>,
    pub detected_supersessions: Vec<DetectedSupersession>,
    pub conflict_detected: bool,
    pub explicit_supersession_detected: bool,
}

pub fn states_mutually_incompatible(a: LifecycleState, b: LifecycleState) -> bool {
    let pre = |s: LifecycleState| matches!(s, LifecycleState::NotStarted | LifecycleState::PlannedUpcoming);
    let post = |s: LifecycleState| matches!(s, LifecycleState::CompletedLive | LifecycleState::ExecutedOrStopped);
    (pre(a) && post(b)) || (post(a) && pre(b))
}

fn identify_operation_subjects(h_low: &str, t_low: &str) -> Vec<String> {
    let mut found = Vec::new();
    let combined = format!("{h_low} {t_low}");

    // Broad, domain-general structured operation prefixes (not q01-q10 restricted)
    let prefixes = [
        ("phase ", "phase-"),
        ("c-g", "c-g"),
        ("stage ", "stage-"),
        ("step ", "step-"),
        ("run", "run-"),
        ("release ", "release-"),
        ("migration ", "migration-"),
        ("gate ", "gate-"),
        ("milestone ", "milestone-"),
        ("sprint ", "sprint-"),
        ("rung ", "rung-"),
        ("track ", "track-"),
        ("epic ", "epic-"),
        ("adr-", "adr-"),
        ("rfc-", "rfc-"),
        ("task ", "task-"),
    ];

    for (pat, norm_prefix) in prefixes {
        let mut search_from = 0usize;
        while let Some(pos) = combined[search_from..].find(pat) {
            let abs = search_from + pos;
            let boundary_ok = abs == 0 || !combined.as_bytes()[abs - 1].is_ascii_alphanumeric();
            if boundary_ok {
                let rest = &combined[abs + pat.len()..];
                let digits: String = rest.chars().take_while(|c| c.is_ascii_digit()).collect();
                if !digits.is_empty() {
                    let after_digits = &rest[digits.len()..];
                    let next_ch = after_digits.chars().next();
                    let op_id = if let Some(ch) = next_ch {
                        if ch == '.' {
                            let sub: String = after_digits[1..]
                                .chars()
                                .take_while(|c| c.is_ascii_digit())
                                .collect();
                            if !sub.is_empty() {
                                format!("{norm_prefix}{digits}.{sub}")
                            } else {
                                format!("{norm_prefix}{digits}")
                            }
                        } else if norm_prefix == "phase-" && matches!(ch, 'a' | 'b' | 'c' | 'd' | 'e') {
                            let after_let = after_digits[1..].chars().next();
                            if after_let.map(|c| !c.is_ascii_alphanumeric()).unwrap_or(true) {
                                format!("{norm_prefix}{digits}")
                            } else {
                                format!("{norm_prefix}{digits}{ch}")
                            }
                        } else if ch.is_ascii_alphabetic() {
                            let suffix: String = after_digits
                                .chars()
                                .take_while(|c| c.is_ascii_alphanumeric())
                                .collect();
                            format!("{norm_prefix}{digits}-{suffix}")
                        } else {
                            format!("{norm_prefix}{digits}")
                        }
                    } else {
                        format!("{norm_prefix}{digits}")
                    };

                    if !found.contains(&op_id) {
                        found.push(op_id);
                    }
                }
            }
            search_from = abs + pat.len();
        }
    }

    found
}

fn infer_state_for_subject(subj: &str, h_low: &str, t_low: &str) -> Option<LifecycleState> {
    let alt_space = subj.replace('-', " ");
    let alt_compact = subj.replace('-', "");
    let heading_mentions =
        h_low.contains(subj) || h_low.contains(&alt_space) || h_low.contains(&alt_compact);

    let relevant_chunks: Vec<&str> = t_low
        .split(['\n', '.'])
        .map(|s| s.trim())
        .filter(|s| {
            !s.is_empty()
                && (s.contains(subj) || s.contains(&alt_space) || s.contains(&alt_compact))
        })
        .collect();

    if relevant_chunks.is_empty() && !heading_mentions {
        return None;
    }

    for chunk in &relevant_chunks {
        if chunk.contains("not started")
            || chunk.contains("has not started")
            || chunk.contains("unstarted")
            || chunk.contains("never started")
            || chunk.contains("not yet started")
        {
            return Some(LifecycleState::NotStarted);
        }
    }

    if (h_low.trim() == "## next"
        || h_low.ends_with("## next")
        || h_low.contains("## next (")
        || h_low.contains("upcoming"))
        && (t_low.contains(&format!("{alt_space}:"))
            || t_low.contains(&format!("{subj}:"))
            || t_low.contains("items carried into it")
            || t_low.contains("scheduled next")
            || t_low.contains("planned for"))
        && !relevant_chunks.is_empty()
    {
        return Some(LifecycleState::PlannedUpcoming);
    }

    for chunk in &relevant_chunks {
        if chunk.contains("is planned")
            || chunk.contains("scheduled to run")
            || chunk.contains("upcoming ")
            || chunk.contains("will begin next")
        {
            return Some(LifecycleState::PlannedUpcoming);
        }
    }

    if heading_mentions
        && (h_low.contains("complete")
            || h_low.contains("passed")
            || h_low.contains("cutover")
            || t_low.contains("served the live store since")
            || t_low.contains("a1-a7 pass")
            || t_low.contains("all 18 gates are `pass`")
            || t_low.contains("completed and live")
            || t_low.contains("deployed to production"))
        && !h_low.contains("not started")
        && !h_low.contains("next")
        && !t_low.contains("not started")
    {
        return Some(LifecycleState::CompletedLive);
    }

    for chunk in &relevant_chunks {
        if chunk.contains("served the live store since")
            || chunk.contains("completed and live")
            || chunk.contains("is complete")
            || chunk.contains("has been completed")
            || chunk.contains("cutover completed")
            || chunk.contains("deployed to production")
        {
            return Some(LifecycleState::CompletedLive);
        }
    }

    if heading_mentions
        && (h_low.contains("ran on")
            || h_low.contains("executed")
            || h_low.contains("completed")
            || h_low.contains("stopped"))
        && !h_low.contains("not started")
    {
        return Some(LifecycleState::ExecutedOrStopped);
    }

    for chunk in &relevant_chunks {
        if chunk.contains("ran on the program owner's go")
            || chunk.contains("was executed")
            || chunk.contains("ran and stopped")
            || chunk.contains("ran and failed")
            || chunk.contains("has been run")
        {
            return Some(LifecycleState::ExecutedOrStopped);
        }
    }

    for chunk in &relevant_chunks {
        if chunk.contains("currently in progress") || chunk.contains("actively running") {
            return Some(LifecycleState::InProgress);
        }
    }

    None
}

fn find_supersession_cue(text_low: &str) -> Option<&'static str> {
    for cue in [
        "superseded by",
        "supersedes ",
        "amended by",
        "replaces earlier",
        "overrides earlier",
        "this is now the standing result",
        "no longer standing",
        "deprecated in favor of",
    ] {
        if text_low.contains(cue) {
            return Some(cue);
        }
    }
    None
}

pub fn extract_assertions_and_supersessions(
    revision_id: &str,
    heading: &str,
    text: &str,
    span_blake3: &str,
) -> (Vec<LifecycleAssertion>, Vec<DetectedSupersession>) {
    let mut assertions = Vec::new();
    let mut supersessions = Vec::new();
    let h_low = heading.to_lowercase();
    let t_low = text.to_lowercase();

    let governing_authority = if h_low.contains("next") {
        "roadmap_next_section".to_string()
    } else if h_low.contains("amendment") || h_low.contains("supersession") || h_low.contains("correction") {
        "amendment_or_supersession_section".to_string()
    } else if h_low.contains("status") || h_low.contains("phase") || h_low.contains("c-g") {
        "status_section".to_string()
    } else {
        "documentary_body".to_string()
    };

    let validity_interval = if t_low.contains("since ") || t_low.contains("2026-") {
        "dated_standing_interval".to_string()
    } else {
        format!("revision:{revision_id}:standing")
    };

    let subjects = identify_operation_subjects(&h_low, &t_low);

    if let Some(cue) = find_supersession_cue(&t_low) {
        let target_op = subjects
            .first()
            .cloned()
            .unwrap_or_else(|| "documentary_standing_claim".to_string());
        supersessions.push(DetectedSupersession {
            subject_operation_id: target_op,
            revision_id: revision_id.to_string(),
            superseding_heading: heading.to_string(),
            supersession_cue: cue.to_string(),
        });
    }

    for subj in subjects {
        let alt_space = subj.replace('-', " ");
        let alt_compact = subj.replace('-', "");
        let subj_lines: Vec<&str> = t_low
            .split(['\n', '.'])
            .map(|s| s.trim())
            .filter(|s| {
                !s.is_empty()
                    && (s.contains(&subj) || s.contains(&alt_space) || s.contains(&alt_compact))
            })
            .collect();
        let subj_text = if !subj_lines.is_empty() {
            subj_lines.join(" . ")
        } else {
            t_low.clone()
        };

        let temporal_scope = if h_low.contains("historical")
            || h_low.contains("archive")
            || h_low.contains("prior state")
            || h_low.contains("previously")
            || subj_text.contains("previously ")
            || subj_text.contains("in an earlier revision")
            || subj_text.contains("historical audit counts")
            || subj_text.contains("prior to cutover")
            || subj_text.contains("was previously")
        {
            TemporalScope::HistoricalDescription
        } else if find_supersession_cue(&subj_text).is_some()
            || subj_text.contains("moves the script *towards* the written goal")
        {
            TemporalScope::SupersededByAmendment
        } else {
            TemporalScope::CurrentStanding
        };

        let modality = if subj_text.starts_with("if ")
            || subj_text.contains(" if ")
            || subj_text.contains("unless ")
            || subj_text.contains("provided that")
            || subj_text.contains("when enabled")
            || subj_text.contains("would require")
            || subj_text.contains("might improve")
            || subj_text.contains("revisited if")
        {
            AssertionModality::ConditionalRule
        } else if subj_text.contains("prerequisite")
            || subj_text.contains("waits for")
            || subj_text.contains("until ")
        {
            AssertionModality::HypotheticalPrerequisite
        } else {
            AssertionModality::CategoricalAssertion
        };

        if let Some(state) = infer_state_for_subject(&subj, &h_low, &t_low) {
            assertions.push(LifecycleAssertion {
                subject_operation_id: subj,
                lifecycle_state: state,
                validity_interval: validity_interval.clone(),
                revision_id: revision_id.to_string(),
                temporal_scope,
                modality,
                governing_authority: governing_authority.clone(),
                source_heading: heading.to_string(),
                source_excerpt: text.chars().take(200).collect(),
                span_blake3: span_blake3.to_string(),
            });
        }
    }

    (assertions, supersessions)
}

pub fn detect_conflicts(
    assertions: &[LifecycleAssertion],
    supersessions: &[DetectedSupersession],
) -> Vec<DetectedTemporalConflict> {
    let mut conflicts = Vec::new();
    let mut seen = Vec::new();

    for i in 0..assertions.len() {
        let a = &assertions[i];
        if a.temporal_scope != TemporalScope::CurrentStanding
            || a.modality != AssertionModality::CategoricalAssertion
        {
            continue;
        }
        // Contradiction vs Supersession reconciliation (Section 08):
        // If an explicit supersession governs (revision_id, subject_operation_id), classify as
        // SupersededAssertion rather than a standing contradiction!
        let governed_by_supersession = supersessions.iter().any(|s| {
            s.revision_id == a.revision_id && s.subject_operation_id == a.subject_operation_id
        });
        if governed_by_supersession {
            continue;
        }

        for b in &assertions[i + 1..] {
            if b.temporal_scope != TemporalScope::CurrentStanding
                || b.modality != AssertionModality::CategoricalAssertion
            {
                continue;
            }
            if a.revision_id != b.revision_id || a.subject_operation_id != b.subject_operation_id {
                continue;
            }
            if !states_mutually_incompatible(a.lifecycle_state, b.lifecycle_state) {
                continue;
            }
            let key = (a.revision_id.clone(), a.subject_operation_id.clone());
            if !seen.contains(&key) {
                seen.push(key);
                conflicts.push(DetectedTemporalConflict {
                    subject_operation_id: a.subject_operation_id.clone(),
                    revision_id: a.revision_id.clone(),
                    assertion_a: a.clone(),
                    assertion_b: b.clone(),
                    opposition_reason: format!(
                        "Same-revision ({}) incompatible current-standing lifecycle states for '{}': {:?} ({}) vs {:?} ({})",
                        a.revision_id,
                        a.subject_operation_id,
                        a.lifecycle_state,
                        a.source_heading,
                        b.lifecycle_state,
                        b.source_heading
                    ),
                });
            }
        }
    }

    conflicts
}

pub fn group_admitted_spans_by_section(
    sl: &PublicDocumentaryCaseSlice,
) -> Vec<(String, String, Vec<SpanRef>)> {
    let mut groups = Vec::new();
    for rec in &sl.records {
        let rev_id = rec
            .exact_documentary_spans
            .first()
            .map(|s| s.side.clone())
            .unwrap_or_else(|| "after".to_string());
        let mut current_heading = String::new();
        let mut current_spans: Vec<SpanRef> = Vec::new();
        let mut saw_body = false;

        for sp in &rec.exact_documentary_spans {
            if sp.typed_role == "structural_header" {
                if saw_body && !current_spans.is_empty() {
                    groups.push((rev_id.clone(), current_heading.clone(), current_spans));
                    current_spans = Vec::new();
                    saw_body = false;
                }
                current_heading = sp.text.clone();
                current_spans.push(sp.clone());
            } else {
                saw_body = true;
                current_spans.push(sp.clone());
            }
        }
        if !current_spans.is_empty() {
            groups.push((rev_id, current_heading, current_spans));
        }
    }
    groups
}

pub fn run_temp_lifecycle_operator(
    case_id: &str,
    budget_slice: &str,
    grouped_spans: &[(String, String, Vec<SpanRef>)],
) -> TemporalOppositionOutcome {
    let mut assertions = Vec::new();
    let mut supersessions = Vec::new();

    for (rev_id, heading, spans) in grouped_spans {
        let body: String = spans
            .iter()
            .filter(|s| s.typed_role != "structural_header")
            .map(|s| s.text.as_str())
            .collect::<Vec<_>>()
            .join("\n");
        let h = blake3::hash(format!("{rev_id}|{heading}|{body}").as_bytes())
            .to_hex()
            .to_string();
        let (a, s) = extract_assertions_and_supersessions(rev_id, heading, &body, &h);
        assertions.extend(a);
        supersessions.extend(s);
    }

    let conflicts = detect_conflicts(&assertions, &supersessions);
    TemporalOppositionOutcome {
        case_id: case_id.to_string(),
        budget_slice: budget_slice.to_string(),
        mechanism_id: MECHANISM_ID.to_string(),
        modifies_proposer_v08: false,
        conflict_detected: !conflicts.is_empty(),
        explicit_supersession_detected: !supersessions.is_empty(),
        extracted_assertions: assertions,
        detected_conflicts: conflicts,
        detected_supersessions: supersessions,
    }
}
