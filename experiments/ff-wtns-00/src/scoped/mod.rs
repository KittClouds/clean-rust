//! Source-reported engineering findings with a separate governing-state channel.
mod interpret;
mod layout;
pub(crate) mod question;
mod reconcile;

use std::{error::Error, path::Path};

use serde::{Deserialize, Serialize};

use crate::{Evidence, Request, extract::evidence, verified_pair};

#[derive(Clone, Copy, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
enum Facet {
    Implementation,
    DatasetReadiness,
    Prerequisites,
    Integration,
    Construction,
    QualificationLimits,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ScopedRequest {
    pair: Request,
    question: String,
    facets: Vec<Facet>,
}

#[derive(Clone, Copy, Serialize, PartialEq, Eq)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
enum Side {
    Before,
    After,
}

#[derive(Clone, Copy, Serialize, PartialEq, Eq)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
enum Predicate {
    FirstProducer,
    ProducerPath,
    FutureCapture,
    DatasetGate,
    LaunchGate,
    PreferredTask,
    HistoricalCensus,
    ReceiptProducer,
    NoBackfill,
    RewardGate,
    CandidateProjection,
    PreferenceAuthority,
    Adoption,
    WorkloadScope,
    WorkloadExclusion,
    IntegrationBoundary,
    PromotionPrerequisites,
    ModelContract,
    IsolatedTrainer,
    FutureCandidate,
    ProposedBuild,
    ConstructionTarget,
    ProposedScale,
    ConstructionDisposition,
    ConstructionVisibility,
    StructuralCensus,
    CountedCapacity,
    ActionSupport,
    SupportQuota,
    VerificationAttribution,
    ReceiptField,
}

#[derive(Clone, Copy, Serialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
enum Commitment {
    SourceAssertion,
    HistoricalMeasurement,
    DecisionRecorded,
    Proposed,
    Requirement,
    ReportedReceipt,
}

#[derive(Serialize)]
struct Atom {
    id: usize,
    evidence_span_id: usize,
    side: Side,
    predicate: Predicate,
    commitment: Commitment,
    negative: bool,
    arguments: Vec<(&'static str, String)>,
}

#[derive(Serialize)]
struct TraceSpan {
    id: usize,
    side: Side,
    evidence: Evidence,
    admission: &'static str,
    reason: &'static str,
}

#[derive(Serialize)]
struct Finding {
    facet: Facet,
    outcome: &'static str,
    statement: String,
    claim_ids: Vec<usize>,
}

#[derive(Serialize)]
struct GoverningState {
    outcome: &'static str,
    current_state: Option<()>,
    reason: &'static str,
    missing_witnesses: Vec<&'static str>,
}

#[derive(Serialize)]
pub struct ScopedResult {
    schema: &'static str,
    subject: String,
    question: String,
    findings: Vec<Finding>,
    governing: GoverningState,
    trace_spans: Vec<TraceSpan>,
    interpretations: Vec<Atom>,
}

pub fn compare_scoped(request: ScopedRequest, base: &Path) -> Result<ScopedResult, Box<dyn Error>> {
    if request.question.trim().is_empty()
        || request.facets.is_empty()
        || request
            .facets
            .iter()
            .enumerate()
            .any(|(i, facet)| request.facets[..i].contains(facet))
    {
        return Err("a nonblank question and unique requested facets are required".into());
    }
    let [before, after] = verified_pair(&request.pair, base)?;
    let Scan {
        trace_spans,
        interpretations,
        unresolved_boundary,
    } = scan_documents(&request.pair, [&before, &after]);
    let mut missing_witnesses = vec!["governing acceptance and effective-time evidence"];
    for (facet, witness) in [
        (
            Facet::Implementation,
            "current producer deployment or operation evidence",
        ),
        (
            Facet::DatasetReadiness,
            "post-change census and dataset gate certification",
        ),
        (
            Facet::Integration,
            "authorized workspace promotion or deployment evidence",
        ),
        (
            Facet::Construction,
            "external release approval or effective release evidence",
        ),
    ] {
        if request.facets.contains(&facet) {
            missing_witnesses.push(witness);
        }
    }
    let findings = request
        .facets
        .into_iter()
        .map(|facet| {
            scoped_finding(
                facet,
                &request.pair.subject,
                &interpretations,
                unresolved_boundary,
            )
        })
        .collect();
    Ok(ScopedResult {
        schema: "wtns.scoped.v1",
        subject: request.pair.subject,
        question: request.question,
        findings,
        governing: GoverningState {
            outcome: "AUTHORITY_UNRESOLVED",
            current_state: None,
            reason: "Source-reported findings do not establish an authenticated governing action or effective state.",
            missing_witnesses,
        },
        trace_spans,
        interpretations,
    })
}

struct Scan {
    trace_spans: Vec<TraceSpan>,
    interpretations: Vec<Atom>,
    unresolved_boundary: bool,
}

fn scoped_finding(
    facet: Facet,
    subject: &str,
    atoms: &[Atom],
    unresolved_boundary: bool,
) -> Finding {
    if unresolved_boundary {
        Finding {
            facet,
            outcome: "UNESTABLISHED",
            statement: "A source has an unresolved document boundary. Interpreted claims remain visible for review.".into(),
            claim_ids: Vec::new(),
        }
    } else {
        reconcile::finding(facet, subject, atoms)
    }
}

fn scan_documents(request: &Request, [before, after]: [&str; 2]) -> Scan {
    let mut trace_spans = Vec::new();
    let mut interpretations = Vec::new();
    let mut unresolved_boundary = false;
    for (side, text, source) in [
        (Side::Before, before, &request.before),
        (Side::After, after, &request.after),
    ] {
        let blocks = layout::blocks(text);
        let subject = &request.subject;
        let qualified_title = blocks.iter().any(|block| {
            block.kind == layout::Kind::Heading
                && crate::markdown::contains_phrase(&text[block.span.clone()], subject)
        });
        let mut state = interpret::Interpreter::new(subject, qualified_title);
        for block in blocks {
            let id = trace_spans.len();
            let before = interpretations.len();
            let raw = &text[block.span.clone()];
            unresolved_boundary |= block.kind == layout::Kind::UnresolvedBoundary;
            state.extract(raw, block.kind, side, id, &mut interpretations);
            let (admission, reason) = if interpretations.len() > before {
                ("CLAIM_CANDIDATE", "one_or_more_source_assertions")
            } else {
                match block.kind {
                    layout::Kind::Heading => ("CONTEXT_ANCHOR", "section_heading"),
                    layout::Kind::Literal => ("CONTEXT_ANCHOR", "literal_metadata_or_code"),
                    layout::Kind::Nonoperative if crate::contextual::adverse(raw) => (
                        "UNRESOLVED_RELEVANT",
                        "potential_qualifier_in_nonoperative_context",
                    ),
                    layout::Kind::Nonoperative => {
                        ("EXCLUDED_IRRELEVANT", "nonoperative_presentation")
                    }
                    layout::Kind::UnresolvedBoundary => {
                        ("UNRESOLVED_RELEVANT", "unresolved_document_boundary")
                    }
                    layout::Kind::StatusBlock => {
                        ("UNRESOLVED_RELEVANT", "record_status_context_unresolved")
                    }
                    layout::Kind::Prose => ("UNRESOLVED_RELEVANT", "uninterpreted_source_prose"),
                }
            };
            trace_spans.push(TraceSpan {
                id,
                side,
                admission,
                reason,
                evidence: evidence(source, text, block.span),
            });
        }
    }
    Scan {
        trace_spans,
        interpretations,
        unresolved_boundary,
    }
}
