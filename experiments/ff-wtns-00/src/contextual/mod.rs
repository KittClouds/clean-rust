//! Question-scoped evidence admission, before the shared WTNS resolver.
mod interpret;

use std::{error::Error, ops::Range, path::Path};

use serde::Serialize;

use crate::extract::evidence;
use crate::markdown::{self, Document, contains_phrase, heading, presentation};
use crate::{Evidence, Request, Source, verified_pair};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
enum Admission {
    ClaimCandidate,
    ContextAnchor,
    ExcludedIrrelevant,
    UnresolvedRelevant,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
enum Predicate {
    State,
    Replacement,
    AuthorityTransfer,
    AuthorityAttestation,
    RecordStatus,
    Report,
    Approval,
    Withdrawal,
    Rejection,
    Qualification,
}

#[derive(Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
enum Status {
    Direct,
    Proposed,
    Reported,
    Conditional,
    Historical,
    Unresolved,
}

#[derive(Clone, Copy, Serialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
enum Relation {
    Reports,
    Rejects,
    Withdraws,
    Qualifies,
    Supersedes,
}

#[derive(Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
enum Effect {
    NotEvaluated,
    Future,
    AtOrBeforeQuery,
    Unresolved,
}

struct Draft<'a> {
    predicate: Predicate,
    commitment: Status,
    value: &'a str,
    prior_value: Option<&'a str>,
    actor: Option<&'a str>,
    negative: bool,
    condition: Option<&'a str>,
    effective: Option<&'a str>,
    // Temporal placement of the event, independently of authority.
    event_time_scope: Effect,
}

impl<'a> Draft<'a> {
    fn new(predicate: Predicate, commitment: Status, value: &'a str) -> Self {
        Self {
            predicate,
            commitment,
            value,
            prior_value: None,
            actor: None,
            negative: false,
            condition: None,
            effective: None,
            event_time_scope: Effect::NotEvaluated,
        }
    }
}

#[derive(Serialize)]
struct Interpretation {
    id: usize,
    evidence_span_id: usize,
    predicate: Predicate,
    commitment: Status,
    value: String,
    prior_value: Option<String>,
    actor: Option<String>,
    negative: bool,
    condition: Option<String>,
    effective: Option<String>,
    event_time_scope: Effect,
}

impl Interpretation {
    fn new(id: usize, evidence_span_id: usize, draft: Draft<'_>) -> Self {
        Self {
            id,
            evidence_span_id,
            predicate: draft.predicate,
            commitment: draft.commitment,
            value: draft.value.into(),
            prior_value: draft.prior_value.map(str::to_owned),
            actor: draft.actor.map(str::to_owned),
            negative: draft.negative,
            condition: draft.condition.map(str::to_owned),
            effective: draft.effective.map(str::to_owned),
            event_time_scope: draft.event_time_scope,
        }
    }
}

#[derive(Serialize)]
struct Edge {
    from_claim_id: usize,
    relation: Relation,
    to_claim_id: usize,
}

#[derive(Serialize)]
struct Span {
    id: usize,
    evidence: Evidence,
    admission: Admission,
    reason: &'static str,
    heading_span_ids: Vec<usize>,
    adjacent_span_ids: Vec<usize>,
    potentially_adverse: bool,
}

#[derive(Default, Serialize)]
struct AdmissionTrace {
    spans: Vec<Span>,
    interpretations: Vec<Interpretation>,
    relations: Vec<Edge>,
}

#[derive(Serialize)]
pub struct ContextualResult {
    schema: &'static str,
    trace: AdmissionTrace,
    pub resolved: markdown::MarkdownResult,
}

pub fn compare_contextual(
    request: Request,
    base: &Path,
) -> Result<ContextualResult, Box<dyn Error>> {
    let [before, after] = verified_pair(&request, base)?;
    let texts = [before.as_str(), after.as_str()];
    let mut docs = markdown::prepare_markdown(&request, texts);
    let mut trace = AdmissionTrace::default();
    let mut values: Vec<_> = docs
        .iter()
        .flat_map(|doc| {
            doc.extracted
                .facts
                .iter()
                .chain(&doc.proposals)
                .chain(&doc.negative)
                .map(|fact| fact.value)
                .chain(doc.extracted.changes.iter().flat_map(|c| [c.from, c.to]))
        })
        .collect();
    values.sort_unstable();
    values.dedup();
    for ((source, text), doc) in [&request.before, &request.after]
        .into_iter()
        .zip(texts)
        .zip(&mut docs)
    {
        admit(&request, source, text, &values, doc, &mut trace);
    }
    link_explicit_objects(&mut trace);
    let mut resolved = markdown::resolve_markdown(&request, texts, docs);
    for reason in trace
        .spans
        .iter()
        .filter(|span| span.admission == Admission::UnresolvedRelevant)
        .map(|span| span.reason)
    {
        if !resolved.decision.missing_obligations.contains(&reason) {
            resolved.decision.missing_obligations.push(reason);
        }
    }
    Ok(ContextualResult {
        schema: "wtns.context.v2",
        trace,
        resolved,
    })
}

pub(crate) fn adverse(line: &str) -> bool {
    [
        "withdrawn",
        "withdrawal",
        "withdrew",
        "revoked",
        "rescinded",
        "rejected",
        "denied",
        "denial",
        "replaced",
        "replaces",
        "not",
        "never",
        "no longer",
        "superseded",
        "rollback",
        "rolled back",
        "reverted",
        "expired",
        "disputed",
        "contradicts",
        "subject to",
        "except",
        "unless",
        "only if",
        "conditional",
    ]
    .into_iter()
    .any(|cue| contains_phrase(line, cue))
}

fn heading_commitment(title: &str) -> Option<Status> {
    let starts = |prefix: &str| {
        title
            .get(..prefix.len())
            .is_some_and(|head| head.eq_ignore_ascii_case(prefix))
            && title[prefix.len()..]
                .chars()
                .next()
                .is_none_or(|c| c.is_whitespace() || matches!(c, ':' | '—' | '-'))
    };
    if ["if", "unless", "conditional", "hypothetical"]
        .into_iter()
        .any(starts)
        || ["subject to", "only if", "pending approval", "assuming"]
            .into_iter()
            .any(|cue| contains_phrase(title, cue))
    {
        Some(Status::Conditional)
    } else if ["draft", "proposal", "proposals", "proposed"]
        .into_iter()
        .any(starts)
    {
        Some(Status::Proposed)
    } else if ["history", "historical", "archive", "previous"]
        .into_iter()
        .any(starts)
    {
        Some(Status::Historical)
    } else if ["quote", "quoted", "report", "reported"]
        .into_iter()
        .any(starts)
    {
        Some(Status::Reported)
    } else if ["examples", "example", "rejected", "superseded"]
        .into_iter()
        .any(starts)
    {
        Some(Status::Unresolved)
    } else {
        None
    }
}

fn lines(text: &str) -> impl Iterator<Item = Range<usize>> {
    let mut start = 0;
    memchr::memchr_iter(b'\n', text.as_bytes())
        .chain(std::iter::once(text.len()))
        .filter_map(move |end| {
            let full = &text[start..end];
            let line = full.trim();
            let left = start + full.len() - full.trim_start().len();
            start = end + 1;
            (!line.is_empty()).then_some(left..left + line.len())
        })
}

fn admit<'a>(
    request: &Request,
    source: &Source,
    text: &'a str,
    values: &[&str],
    doc: &mut Document<'a>,
    trace: &mut AdmissionTrace,
) {
    let first = trace.spans.len();
    let mut atoms = inherited(doc).into_iter().peekable();
    let mut excluded: Vec<_> = doc.excluded.iter().collect();
    excluded.sort_unstable_by_key(|item| item.span.start);
    let mut excluded = excluded.into_iter().peekable();
    let mut pending = std::mem::take(&mut doc.extracted.unread);
    pending.sort_unstable_by_key(|span| span.start);
    let mut pending = pending.into_iter().peekable();
    let mut parents = Vec::<(usize, usize, Option<Status>)>::new();
    let mut suppressed = Vec::new();
    let mut staged = Vec::new();
    let mut prior = None;
    let as_of = request.as_of.as_deref();
    let expired =
        matches!((as_of, source.effective_until.as_deref()), (Some(at), Some(end)) if at >= end);
    for range in lines(text) {
        let line = &text[range.clone()];
        let id = first + staged.len();
        let scope = excluded
            .next_if(|item| item.span == range)
            .map(|item| item.reason);
        let was_pending = pending.next_if(|span| *span == range).is_some();
        let heading = (scope == Some("section_heading"))
            .then(|| heading(line))
            .flatten();
        if let Some((level, _)) = heading {
            parents.retain(|(ancestor, _, _)| *ancestor < level);
            prior = None;
        }
        let commitment = parents.iter().find_map(|(_, _, commitment)| *commitment);
        if commitment.is_some() && heading.is_none() {
            suppressed.push(range.clone());
        }
        let first_atom = trace.interpretations.len();
        let mut adverse_here = adverse(line);
        while let Some((_, mut draft)) = atoms.next_if(|(start, _)| *start < range.end) {
            adverse_here |= draft.negative;
            if let Some(commitment) = commitment {
                draft.commitment = commitment;
            }
            push_atom(trace, id, draft);
        }
        let admitted_atoms = trace.interpretations.len() > first_atom;
        let possible = if was_pending && !admitted_atoms && scope.is_none() && commitment.is_none()
        {
            interpret::interpret(presentation(line), &request.subject, values, as_of, expired)
        } else {
            None
        };
        let (admission, reason) =
            if let Some(interpretation) = possible {
                for draft in interpretation.claims {
                    push_atom(trace, id, draft);
                }
                trace.relations.extend(interpretation.edges.into_iter().map(
                    |(from, relation, to)| Edge {
                        from_claim_id: first_atom + from,
                        relation,
                        to_claim_id: first_atom + to,
                    },
                ));
                interpretation.unresolved.map_or(
                    (Admission::ClaimCandidate, "contextual_interpretation"),
                    |reason| (Admission::UnresolvedRelevant, reason),
                )
            } else if commitment.is_some()
                && heading.is_none()
                && (admitted_atoms || was_pending || adverse_here)
            {
                (
                    Admission::UnresolvedRelevant,
                    "claim_under_nonoperative_heading",
                )
            } else if was_pending {
                (
                    Admission::UnresolvedRelevant,
                    "uninterpreted_relevant_content",
                )
            } else if admitted_atoms {
                (Admission::ClaimCandidate, "typed_statement")
            } else if let Some((_, title)) = heading {
                if adverse_here
                    && (contains_phrase(title, &request.subject)
                        || values.iter().any(|value| contains_phrase(title, value)))
                {
                    (
                        Admission::UnresolvedRelevant,
                        "material_assertion_in_heading",
                    )
                } else {
                    (Admission::ContextAnchor, "section_heading")
                }
            } else if let Some(reason) = scope {
                match reason {
                    "blockquote" | "nonoperative_section" if adverse_here => (
                        Admission::UnresolvedRelevant,
                        "adverse_statement_in_nonoperative_context",
                    ),
                    "blockquote" | "nonoperative_section" => (Admission::ContextAnchor, reason),
                    _ if adverse_here && reason.starts_with("auxiliary") => (
                        Admission::UnresolvedRelevant,
                        "adverse_statement_in_auxiliary_context",
                    ),
                    _ => (Admission::ExcludedIrrelevant, reason),
                }
            } else {
                (Admission::UnresolvedRelevant, "unaccounted_source_span")
            };
        if admission == Admission::UnresolvedRelevant {
            doc.extracted.unread.push(range.clone());
        }
        let previous: Option<usize> = prior;
        if let Some(prev) = previous {
            let previous_span: &mut Span = &mut staged[prev - first];
            previous_span.adjacent_span_ids.push(id);
        }
        staged.push(Span {
            id,
            evidence: evidence(source, text, range),
            admission,
            reason,
            heading_span_ids: parents.iter().map(|(_, id, _)| *id).collect(),
            adjacent_span_ids: previous.into_iter().collect(),
            potentially_adverse: adverse_here,
        });
        prior = heading.is_none().then_some(id);
        if let Some((level, title)) = heading {
            parents.push((level, id, heading_commitment(title)));
        }
    }
    let eligible = |start| {
        suppressed
            .binary_search_by_key(&start, |span| span.start)
            .is_err()
    };
    doc.extracted.facts.retain(|fact| eligible(fact.span.start));
    doc.extracted
        .changes
        .retain(|change| eligible(change.span.start));
    doc.extracted
        .transfers
        .retain(|change| eligible(change.span.start));
    doc.authority.retain(|fact| eligible(fact.span.start));
    doc.record_status.retain(|(_, span)| eligible(span.start));
    doc.negative.retain(|fact| eligible(fact.span.start));
    doc.proposals.retain(|fact| eligible(fact.span.start));
    // Keep the nested resolver's receipts consistent with the spans reopened
    // by contextual admission.
    doc.excluded.retain(|item| {
        doc.extracted
            .unread
            .binary_search_by_key(&item.span.start, |span| span.start)
            .is_err()
    });
    trace.spans.extend(staged);
}

fn push_atom(trace: &mut AdmissionTrace, span: usize, draft: Draft<'_>) {
    let id = trace.interpretations.len();
    trace
        .interpretations
        .push(Interpretation::new(id, span, draft));
}

fn link_explicit_objects(trace: &mut AdmissionTrace) {
    for claim in &trace.interpretations {
        let (relation, value, commitment) = match claim.predicate {
            Predicate::Replacement if claim.commitment == Status::Direct => (
                Relation::Supersedes,
                claim.prior_value.as_deref(),
                Status::Direct,
            ),
            Predicate::Rejection if claim.commitment == Status::Direct => (
                Relation::Rejects,
                Some(claim.value.as_str()),
                Status::Proposed,
            ),
            _ => continue,
        };
        let mut targets = trace.interpretations.iter().filter(|target| {
            let from = &trace.spans[claim.evidence_span_id].evidence;
            let to = &trace.spans[target.evidence_span_id].evidence;
            target.predicate == Predicate::State
                && target.commitment == commitment
                && !target.negative
                && Some(target.value.as_str()) == value
                && (matches!(relation, Relation::Supersedes)
                    || (from.source_id == to.source_id && from.version_id == to.version_id))
        });
        if let (Some(target), None) = (targets.next(), targets.next()) {
            trace.relations.push(Edge {
                from_claim_id: claim.id,
                relation,
                to_claim_id: target.id,
            });
        }
    }
}

fn inherited<'a>(doc: &Document<'a>) -> Vec<(usize, Draft<'a>)> {
    let mut out = Vec::new();
    for (facts, predicate, status, negative) in [
        (
            &doc.extracted.facts,
            Predicate::State,
            Status::Direct,
            false,
        ),
        (&doc.negative, Predicate::State, Status::Direct, true),
        (&doc.proposals, Predicate::State, Status::Proposed, false),
        (
            &doc.authority,
            Predicate::AuthorityAttestation,
            Status::Direct,
            false,
        ),
    ] {
        for fact in facts {
            // WTNS-01 admits declared proposals as provisional values for
            // comparison. Their actual commitment remains PROPOSED.
            if predicate == Predicate::State
                && !negative
                && matches!(status, Status::Direct)
                && doc
                    .proposals
                    .iter()
                    .any(|p| p.span == fact.span && p.value == fact.value)
            {
                continue;
            }
            let mut draft = Draft::new(predicate, status, fact.value);
            draft.negative = negative;
            out.push((fact.span.start, draft));
        }
    }
    for (changes, predicate) in [
        (&doc.extracted.changes, Predicate::Replacement),
        (&doc.extracted.transfers, Predicate::AuthorityTransfer),
    ] {
        for change in changes {
            let mut draft = Draft::new(predicate, Status::Direct, change.to);
            draft.prior_value = Some(change.from);
            draft.effective = Some(change.effective);
            out.push((change.span.start, draft));
        }
    }
    for (status, span) in &doc.record_status {
        let value = match status {
            crate::Status::Operative => "operative",
            crate::Status::Proposal => "proposal",
            crate::Status::Unknown => "unknown",
        };
        out.push((
            span.start,
            Draft::new(Predicate::RecordStatus, Status::Direct, value),
        ));
    }
    out.sort_by_key(|(start, _)| *start);
    out
}
