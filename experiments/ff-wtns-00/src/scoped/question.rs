//! Question selectors and documentary findings above the scoped interpreter.
mod documentary;
mod select;

use std::{error::Error, path::Path};

use serde::{Deserialize, Serialize};

use super::{Atom, Facet, Predicate, Scan, Side, TraceSpan, scan_documents, scoped_finding};
use crate::{
    CurrentState, Evidence, Outcome, Request, Source, markdown, valid_atom, verified_pair,
};

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Pair {
    subject: Option<String>,
    as_of: Option<String>,
    before: Source,
    after: Source,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct GoverningPolicy {
    subject: String,
    authority: String,
    trusted_source_ids: Vec<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct QuestionRequest {
    pair: Pair,
    question: String,
    facets: Option<Vec<Facet>>,
    governing_policy: Option<GoverningPolicy>,
}

#[derive(Serialize)]
struct AuthorityFinding {
    outcome: Outcome,
    current_state: Option<CurrentState>,
    authority_basis: &'static str,
    evidence: Vec<Evidence>,
    missing_witnesses: Vec<&'static str>,
    conflicts: Vec<&'static str>,
}

#[derive(Clone, Copy, Serialize, PartialEq, Eq)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
enum FindingScope {
    Documentary,
    Governing,
}

#[derive(Serialize)]
struct QuestionFinding {
    facet: String,
    label: String,
    discovery: Vec<&'static str>,
    scope: FindingScope,
    outcome: &'static str,
    statement: String,
    atom_refs: Vec<usize>,
    documentary_refs: Vec<usize>,
    evidence_refs: Vec<usize>,
    adverse_evidence_refs: Vec<usize>,
    unresolved: Vec<&'static str>,
}

#[derive(Serialize)]
pub struct QuestionResult {
    schema: &'static str,
    subject: String,
    subject_basis: &'static str,
    question: String,
    selection_mode: &'static str,
    findings: Vec<QuestionFinding>,
    governing: AuthorityFinding,
    interpretations: Vec<Atom>,
    documentary_atoms: Vec<documentary::Record>,
    trace_spans: Vec<TraceSpan>,
}

fn unknown_authority(reason: &'static str) -> AuthorityFinding {
    AuthorityFinding {
        outcome: Outcome::AuthorityUnresolved,
        current_state: None,
        authority_basis: "unestablished",
        evidence: Vec::new(),
        missing_witnesses: vec![reason],
        conflicts: Vec::new(),
    }
}

fn governing(
    request: &Request,
    [before, after]: [&str; 2],
    policy: Option<&GoverningPolicy>,
) -> AuthorityFinding {
    let Some(policy) = policy else {
        return unknown_authority("explicit trusted authority and scoped governing record");
    };
    let sources = [&request.before, &request.after];
    if policy.subject != request.subject
        || !valid_atom(&policy.authority)
        || sources.iter().any(|s| {
            s.authority.as_deref() != Some(policy.authority.as_str())
                || !policy.trusted_source_ids.contains(&s.source_id)
        })
    {
        return unknown_authority(
            "the supplied policy does not bind both pinned source identities and their declared authority",
        );
    }
    let docs = markdown::prepare_markdown(request, [before, after]);
    let attested = docs.iter().all(|doc| {
        !doc.authority.is_empty() && doc.authority.iter().all(|a| a.value == policy.authority)
    });
    if !attested {
        return unknown_authority(
            "an explicit authority attestation for this subject in each pinned record",
        );
    }
    let mut authority_evidence: Vec<_> = docs
        .iter()
        .zip(sources.into_iter().zip([before, after]))
        .flat_map(|(doc, (source, text))| {
            doc.authority
                .iter()
                .map(move |a| crate::extract::evidence(source, text, a.span.clone()))
        })
        .collect();
    let decision = markdown::resolve_markdown(request, [before, after], docs).decision;
    authority_evidence.extend(
        decision
            .prior_claims
            .into_iter()
            .chain(decision.replacement_claims)
            .map(|claim| claim.evidence),
    );
    authority_evidence.extend(
        decision
            .factual_transition
            .map(|transition| transition.evidence),
    );
    let mut missing = decision.missing_obligations;
    missing.extend(decision.unresolved_authority);
    AuthorityFinding {
        outcome: decision.outcome,
        current_state: decision.current_state,
        authority_basis: "explicit_caller_policy_and_source_attestations",
        evidence: authority_evidence,
        missing_witnesses: missing,
        conflicts: decision.conflicts,
    }
}

impl QuestionFinding {
    fn documentary(facet: String, label: String, discovery: Vec<&'static str>) -> Self {
        Self {
            facet,
            label,
            discovery,
            scope: FindingScope::Documentary,
            outcome: "UNESTABLISHED",
            statement:
                "The pinned comparison lacks a complete, attributable witness for this dimension."
                    .into(),
            atom_refs: Vec::new(),
            documentary_refs: Vec::new(),
            evidence_refs: Vec::new(),
            adverse_evidence_refs: Vec::new(),
            unresolved: vec!["comparable scope-bound source witnesses"],
        }
    }

    fn finish(&mut self) {
        for ids in [&mut self.evidence_refs, &mut self.adverse_evidence_refs] {
            ids.sort_unstable();
            ids.dedup();
        }
        if self.outcome != "UNESTABLISHED" {
            self.unresolved.clear();
        }
    }
}

pub fn compare_question(
    input: QuestionRequest,
    base: &Path,
) -> Result<QuestionResult, Box<dyn Error>> {
    if input.question.trim().is_empty()
        || input.question.len() > 4096
        || input.facets.as_ref().is_some_and(|f| {
            f.is_empty()
                || f.iter()
                    .enumerate()
                    .any(|(i, facet)| f[..i].contains(facet))
        })
    {
        return Err("a nonblank question and unique optional manual facets are required".into());
    }
    let subject_declared = input.pair.subject.is_some();
    let mut request = Request {
        subject: input.pair.subject.unwrap_or_else(|| "Document".into()),
        as_of: input.pair.as_of,
        before: input.pair.before,
        after: input.pair.after,
    };
    let [before, after] = verified_pair(&request, base)?;
    let texts = [before.as_str(), after.as_str()];
    let subject_basis = if subject_declared {
        "caller_subject"
    } else if let Some(subject) = select::subject(&input.question, texts) {
        request.subject = subject;
        "question_and_source_titles"
    } else {
        "document_pair"
    };
    let Scan {
        mut trace_spans,
        interpretations,
        unresolved_boundary,
    } = scan_documents(&request, texts);
    let documentary_atoms = documentary::extract(&request.subject, &mut trace_spans);
    let authority = if unresolved_boundary {
        unknown_authority("resolved source presentation boundaries")
    } else {
        governing(&request, texts, input.governing_policy.as_ref())
    };
    let selected = select::discover(
        &input.question,
        &interpretations,
        &trace_spans,
        input.facets.as_deref(),
    );
    let manual = input.facets.is_some();
    let mut findings = Vec::new();
    for choice in selected {
        let found = scoped_finding(
            choice.facet,
            &request.subject,
            &interpretations,
            unresolved_boundary,
        );
        let mut finding =
            QuestionFinding::documentary(choice.key.into(), choice.label.into(), choice.reasons);
        finding.outcome = found.outcome;
        finding.statement = found.statement;
        finding.atom_refs = found.claim_ids;
        finding.evidence_refs.extend(
            finding
                .atom_refs
                .iter()
                .map(|id| interpretations[*id].evidence_span_id),
        );
        select::qualify(
            &mut finding,
            choice.facet,
            &interpretations,
            &documentary_atoms,
        );
        finding.finish();
        findings.push(finding);
    }
    if !manual {
        documentary::find(
            &input.question,
            &request.subject,
            &documentary_atoms,
            unresolved_boundary,
            &mut findings,
        );
    }
    let source_promotes = interpretations
        .iter()
        .any(|a| a.predicate == Predicate::PromotionPrerequisites);
    if select::asks_authority(&input.question)
        || input.governing_policy.is_some()
        || (source_promotes && select::broad(&input.question))
    {
        let mut finding = QuestionFinding::documentary(
            "GOVERNING_STATE".into(),
            "Governing state".into(),
            vec![if source_promotes {
                "promotion_precondition"
            } else {
                "question_or_explicit_policy"
            }],
        );
        finding.scope = FindingScope::Governing;
        finding.outcome = match authority.outcome {
            Outcome::SupportedChange => "SUPPORTED_CHANGE",
            Outcome::NoSupportedChange => "NO_SUPPORTED_CHANGE",
            Outcome::Conflict => "CONFLICT",
            Outcome::InsufficientEvidence => "INSUFFICIENT_EVIDENCE",
            Outcome::AuthorityUnresolved => "AUTHORITY_UNRESOLVED",
        };
        finding.statement = authority.current_state.as_ref().map_or_else(
            || {
                "The supplied sources do not determine the governing state at the requested scope."
                    .into()
            },
            |state| {
                format!(
                    "Under the supplied policy, {} governs {} with recorded value {}.",
                    state.authority, request.subject, state.value
                )
            },
        );
        finding.unresolved = authority.missing_witnesses.clone();
        findings.push(finding);
    }
    if findings.is_empty() {
        findings.push(QuestionFinding::documentary(
            "DOCUMENTARY_CHANGE".into(),
            "Documented change".into(),
            vec!["question_fallback"],
        ));
    }
    Ok(QuestionResult {
        schema: "wtns.question.v1",
        subject: request.subject,
        subject_basis,
        question: input.question,
        selection_mode: if manual { "manual" } else { "automatic" },
        findings,
        governing: authority,
        interpretations,
        documentary_atoms,
        trace_spans,
    })
}
